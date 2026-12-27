pragma Singleton
// Nyxus Suxyn — the Row's model: pinned apps merged with real open windows.
//
// The shell had no window list at all. You could launch things from the bar
// and then had no way to see what was open or switch to it without Alt+Tab —
// which is the one thing every Windows and macOS user does with the taskbar a
// hundred times a day. This is that, built on the wlr foreign-toplevel
// protocol through Quickshell's ToplevelManager, so it is real window state
// and not a guess.
//
// Shape of an entry (HORIZON §2, "the Row"):
//   key      stable id — the pin id, or the appId for an unpinned window
//   name     what the user calls it
//   icon     icon-theme name
//   exec     what to run when it is not running (empty for unpinned)
//   windows  the live Toplevel objects, in the order the compositor gave them
//   running  windows.length > 0
//   focused  one of its windows is the active toplevel
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick

Singleton {
    id: tasks

    // Shipped pins stay on the Line. Extra pins come from settings.json
    // `bar_pins` so right-click / Settings can add and remove apps.
    readonly property var shippedPins: [
        { key: "browser",  name: qsTr("Web"),      icon: "chromium",                exec: "chromium",
          match: ["chromium", "chrome", "google-chrome", "firefox"] },
        { key: "files",    name: qsTr("Files"),    icon: "nyxus-files",             exec: "nyxus-files",
          match: ["nautilus", "org.gnome.nautilus", "nemo", "thunar", "nyxus-files"] },
        { key: "terminal", name: qsTr("Terminal"), icon: "nyxus-terminal",          exec: "ghostty",
          match: ["com.mitchellh.ghostty", "ghostty", "kitty", "alacritty", "foot"] },
        // ONE player: nyxus-media (TRK-931). key is "media" so the
        // appId-substring fallback matches io.nyxus.media. Do not pin
        // audacious — Start no longer has a Music→audacious tile, and lean
        // never packaged it.
        { key: "media",    name: qsTr("Media"),    icon: "nyxus-media",             exec: "nyxus-media",
          match: ["io.nyxus.media", "nyxus-media"] },
        // QML Settings.qml is a FloatingWindow with appId `org.quickshell`.
        // PATH `nyxus-settings` is NYXUS Panel (`io.nyxus.settings`) — stars
        // + orbs, the other product. Matching that id made the pin think
        // Settings was not running, so a click EXECd the panel on top of
        // the window that was already open (owner 2026-08-19).
        { key: "settings", name: qsTr("Settings"), icon: "nyxus-settings",          exec: "@settings",
          match: ["org.quickshell"] }
        // match is exact appId only. Do NOT use the key-substring fallback
        // for this pin: p.key "settings" is inside `io.nyxus.settings`
        // (NYXUS Panel). That is what made a Settings click raise stars+orbs
        // even after exec was already `@settings`.
    ]

    readonly property var extraPins: {
        void SettingsStore.loaded;
        var v = (SettingsStore.doc && SettingsStore.doc.bar_pins) || [];
        return (v && v.length) ? v : [];
    }

    // Shipped pins the user has taken off the bar (keys). Stored the same way
    // as bar_pins so "Unpin" works on every pinned app, not only added ones.
    readonly property var hiddenShipped: {
        void SettingsStore.loaded;
        var v = (SettingsStore.doc && SettingsStore.doc.bar_pins_hidden) || [];
        return (v && v.length) ? v : [];
    }
    // The order the user chose with Move left / Move right (keys). Pins not
    // in the list keep their default place after the ones that are.
    readonly property var pinOrder: {
        void SettingsStore.loaded;
        var v = (SettingsStore.doc && SettingsStore.doc.bar_pin_order) || [];
        return (v && v.length) ? v : [];
    }

    readonly property var pinned: {
        var out = [];
        var seen = {};
        var i, e;
        for (i = 0; i < shippedPins.length; i++) {
            if (hiddenShipped.indexOf(shippedPins[i].key) >= 0)
                continue;
            out.push(shippedPins[i]);
            seen[String(shippedPins[i].exec)] = true;
        }
        for (i = 0; i < extraPins.length; i++) {
            e = extraPins[i];
            if (!e || !e.exec || seen[String(e.exec)])
                continue;
            seen[String(e.exec)] = true;
            out.push({
                key: e.key || ("pin:" + e.exec),
                name: e.name || e.exec,
                icon: e.icon || "application-x-executable",
                exec: e.exec,
                match: (e.match && e.match.length) ? e.match
                       : [String(e.exec).toLowerCase()]
            });
        }
        if (pinOrder.length) {
            var rank = function (k) {
                var r = pinOrder.indexOf(k);
                return r < 0 ? 1000 : r;
            };
            // stable: carry the default index as the tie-break
            var tagged = out.map(function (p, ix) { return { p: p, ix: ix }; });
            tagged.sort(function (a, b) {
                return (rank(a.p.key) - rank(b.p.key)) || (a.ix - b.ix);
            });
            out = tagged.map(function (t) { return t.p; });
        }
        return out;
    }

    function isPinnedExec(exec) {
        var p = pinned;
        for (var i = 0; i < p.length; i++)
            if (p[i].exec === exec)
                return true;
        return false;
    }

    function _shippedByExec(exec) {
        for (var i = 0; i < shippedPins.length; i++)
            if (shippedPins[i].exec === exec)
                return shippedPins[i];
        return null;
    }

    // ══ A FILE IN A COMMAND (T-0135, W1-21) ═══════════════════════════════
    // A pin is a line for `sh -c`; a shortcut on the desktop is the Exec= line of a .desktop file. A file name may
    // hold anything but "/" (a space, a quote, `;`, `$(...)`, even a new line), and unquoted it ran as a command
    // when the pin was clicked. One quoting for each of the two, and nothing else builds such a line.
    function openLine(path) {
        var s = String(path);
        return "xdg-open " + (/^[A-Za-z0-9_@%+=:,./-]+$/.test(s) ? s : "'" + s.replace(/'/g, "'\\''") + "'");
    }
    // Exec= is read twice: the entry's own escapes (\\, \n ...) first, then the quotes. A name with a % goes as a
    // file:// address instead: %f and its like are field codes, and the desktop that starts these knows no "%%".
    // Every escape in the address begins with a digit, so none of them can be taken for a code.
    function openEntry(path) {
        var s = String(path);
        if (s.indexOf("%") >= 0)
            return "xdg-open file://" + s.replace(/[\x00-\x7f]/g, function (c) {
                return /[A-Za-z0-9_.\/-]/.test(c) ? c : "%" + ("0" + c.charCodeAt(0).toString(16).toUpperCase()).slice(-2);
            });
        s = s.replace(/([\\"`$])/g, "\\$1");
        return "xdg-open \"" + s.replace(/\\/g, "\\\\").replace(/\n/g, "\\n").replace(/\r/g, "\\r").replace(/\t/g, "\\t") + "\"";
    }
    // The file a pin made by "Pin to bar" opens, "" for any other pin. Those from before T-0135 hold the bare path.
    function pinnedFile(entry, ex) {
        var s = String(ex || "");
        if (!entry || entry.icon !== "folder") return "";
        if (s.indexOf("xdg-open /") === 0) return s.slice(9);
        return /^xdg-open '\/[\s\S]*'$/.test(s) ? s.slice(10, -1).replace(/'\\''/g, "'") : "";
    }
    function oneLine(name) { return String(name).replace(/[\x00-\x1f\x7f]+/g, " "); }

    function pinApp(exec, name, icon) {
        if (!exec)
            return;
        if (isPinnedExec(exec))
            return;
        // A shipped app the user unpinned comes back as itself.
        var sp = _shippedByExec(exec);
        if (sp) {
            var hid = hiddenShipped.filter(function (k) { return k !== sp.key; });
            SettingsStore.setValue("bar_pins_hidden", hid);
            return;
        }
        var extra = extraPins.slice();
        extra.push({
            key: "pin:" + exec,
            name: name || exec,
            icon: icon || "application-x-executable",
            exec: exec,
            match: [String(exec).toLowerCase()]
        });
        SettingsStore.setValue("bar_pins", extra);
    }

    function unpinApp(exec) {
        var sp = _shippedByExec(exec);
        if (sp) {
            if (hiddenShipped.indexOf(sp.key) < 0) {
                var hid = hiddenShipped.slice();
                hid.push(sp.key);
                SettingsStore.setValue("bar_pins_hidden", hid);
            }
            return;
        }
        var extra = extraPins.slice();
        var next = [];
        for (var i = 0; i < extra.length; i++)
            if (extra[i].exec !== exec)
                next.push(extra[i]);
        SettingsStore.setValue("bar_pins", next);
    }

    // Every pinned app can be taken off the bar, shipped or added.
    function canUnpin(exec) {
        return !!exec && isPinnedExec(exec);
    }

    // Move a pinned app one place left (-1) or right (+1).
    function movePin(key, dir) {
        var keys = pinned.map(function (p) { return p.key; });
        var i = keys.indexOf(key);
        var j = i + dir;
        if (i < 0 || j < 0 || j >= keys.length)
            return false;
        var t = keys[i];
        keys[i] = keys[j];
        keys[j] = t;
        SettingsStore.setValue("bar_pin_order", keys);
        return true;
    }
    function pinIndex(key) {
        for (var i = 0; i < pinned.length; i++)
            if (pinned[i].key === key)
                return i;
        return -1;
    }

    readonly property var _live: ToplevelManager.toplevels
                                 ? ToplevelManager.toplevels.values : []
    readonly property var active: ToplevelManager.activeToplevel
    // Hyprland 0.55 + qs 0.3: foreign-toplevel can be empty while
    // `hyprctl clients` is not. The Row then never gains an icon when you
    // open something. Count forces _assemble to re-run as clients come and go.
    readonly property int _hyprN: (Hyprland.toplevels && Hyprland.toplevels.values)
                                  ? Hyprland.toplevels.values.length : 0

    readonly property var entries: _assemble(_live, active, tasks._hyprN, pinned)
    // settings-freeze-1212: the bar's tiles are counted, not listed (model: Tasks.entries.length) and each reads its own entry.
    // `entries` is a new list on every open, close and focus change, so a Repeater over it threw away and rebuilt every tile on
    // the bar each time any window came or went. This stands in for the last tile while it goes.
    readonly property var noEntry: ({ key: "", name: "", icon: "", exec: "", appId: "", windows: [], pinned: false, running: false, focused: false })

    // lastIpcObject is stale until Hyprland.refreshToplevels() (13pu3 / Frame
    // WIP-117). Event-driven debounce, not a heartbeat: one fetch per burst.
    Timer {
        id: ipcCoalesce
        interval: 40
        repeat: false
        onTriggered: Hyprland.refreshToplevels()
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) { ipcCoalesce.restart(); }
    }
    Component.onCompleted: Hyprland.refreshToplevels()

    // Rebuilt whenever the window set or the focus changes. The list is short
    // (a desktop with 40 windows is a rare day) so a plain rebuild is cheaper
    // and far easier to reason about than an incrementally patched model.
    function _assemble(live, act, hyprN, pinList) {
        var out = [];
        var taken = {};
        var pins = pinList || pinned;

        for (var i = 0; i < pins.length; i++) {
            var p = pins[i];
            var wins = [];
            for (var j = 0; j < live.length; j++) {
                var id = (live[j].appId || "").toLowerCase();
                if (!id || taken[j]) continue;
                if (p.key === "settings") {
                    if (tasks.isQmlSettingsWindow(live[j])) {
                        wins.push(live[j]);
                        taken[j] = true;
                    }
                    continue;
                }
                if (id === "org.quickshell") {
                    if (tasks.qsTitleKey(live[j].title) === p.key) {
                        wins.push(live[j]);
                        taken[j] = true;
                    }
                    continue;
                }
                if (p.match.indexOf(id) >= 0 || id.indexOf(p.key) >= 0) {
                    wins.push(live[j]);
                    taken[j] = true;
                }
            }
            out.push({
                key: p.key, name: p.name, icon: p.icon, exec: p.exec,
                windows: wins, pinned: true,
                running: wins.length > 0,
                focused: act !== null && wins.indexOf(act) >= 0
            });
        }

        // Anything open that is not pinned still gets a place. A window you
        // cannot see in the taskbar is a window you cannot get back to.
        var extra = {};
        for (var k = 0; k < live.length; k++) {
            if (taken[k]) continue;
            var aid = (live[k].appId || "window").toLowerCase();
            var qsk = aid === "org.quickshell" ? tasks.qsTitleKey(live[k].title) : "";
            if (qsk.length)
                aid = "qs:" + qsk;
            if (!extra[aid]) {
                var de = qsk.length ? null : DesktopEntries.heuristicLookup(aid);
                extra[aid] = {
                    key: "w:" + aid,
                    name: qsk.length ? String(live[k].title || "").split(" — ")[0].trim()
                        : ((de && de.name) ? de.name : _titleCase(aid)),
                    icon: qsk.length ? tasks.qsIconFor(qsk) : tasks.iconForToplevel(live[k], de),
                    exec: "", appId: String(live[k].appId || ""),
                    windows: [], pinned: false,
                    running: true, focused: false
                };
                out.push(extra[aid]);
            }
            extra[aid].windows.push(live[k]);
            if (act === live[k]) extra[aid].focused = true;
        }

        // Hyprland 0.55: foreign-toplevel can be empty while clients exist.
        // hyprN is only a rebuild trigger; the live list is Hyprland.toplevels.
        var hypr = (Hyprland.toplevels && Hyprland.toplevels.values)
                   ? Hyprland.toplevels.values : [];
        hyprN = hypr.length;
        for (var hi = 0; hi < hypr.length; hi++) {
            var ht = hypr[hi];
            var ipc = ht.lastIpcObject || {};
            var cls = String(ipc["class"] || "").toLowerCase();
            if (!cls)
                continue;
            var wsObj = ipc.workspace;
            var wsName = (wsObj && typeof wsObj === "object")
                         ? String(wsObj.name || "") : String(wsObj || "");
            var wobj = ht.wayland ? ht.wayland : {
                appId: cls,
                title: String(ipc.title || ""),
                minimized: wsName.indexOf("special") >= 0,
                hyprAddress: ht.address,
                activate: function () {}
            };
            var qsk2 = cls === "org.quickshell" ? tasks.qsTitleKey(ipc.title) : "";
            if (qsk2.length)
                cls = "qs:" + qsk2;
            var pinKey = "";
            if (qsk2.length) {
                for (var pk = 0; pk < pinned.length; pk++)
                    if (pinned[pk].key === qsk2)
                        pinKey = qsk2;
            } else {
                pinKey = tasks.pinKeyForClass(cls);
            }
            var target = null;
            var ei, wi, wins;
            if (pinKey) {
                for (ei = 0; ei < out.length; ei++) {
                    if (out[ei].key === pinKey) {
                        target = out[ei];
                        break;
                    }
                }
            }
            if (!target) {
                for (ei = 0; ei < out.length; ei++) {
                    if (out[ei].key === "w:" + cls) {
                        target = out[ei];
                        break;
                    }
                    wins = out[ei].windows || [];
                    for (wi = 0; wi < wins.length; wi++) {
                        if (ht.wayland && wins[wi] === ht.wayland)
                            target = out[ei];
                        if (wins[wi].hyprAddress && wins[wi].hyprAddress === ht.address)
                            target = out[ei];
                    }
                    if (target)
                        break;
                }
            }
            if (!target) {
                var de2 = qsk2.length ? null : DesktopEntries.heuristicLookup(cls);
                target = {
                    key: "w:" + cls,
                    name: qsk2.length ? String(ipc.title || "").split(" — ")[0].trim()
                        : ((de2 && de2.name) ? de2.name : tasks._titleCase(cls)),
                    icon: qsk2.length ? tasks.qsIconFor(qsk2) : tasks.iconForToplevel(wobj, de2),
                    exec: "", appId: String(ipc["class"] || ""),
                    windows: [], pinned: false,
                    running: true, focused: false
                };
                out.push(target);
            }
            var already = false;
            for (wi = 0; wi < target.windows.length; wi++) {
                if (target.windows[wi] === wobj)
                    already = true;
                if (ht.wayland && target.windows[wi] === ht.wayland)
                    already = true;
                if (target.windows[wi].hyprAddress
                        && target.windows[wi].hyprAddress === ht.address)
                    already = true;
            }
            if (!already)
                target.windows.push(wobj);
            target.running = target.windows.length > 0;
            if (Hyprland.activeToplevel === ht)
                target.focused = true;
        }
        return out;
    }

    // ── the shell's own windows (QA 2026-11-20) ──────────────────────────
    // Every FloatingWindow this shell opens (Files, Notes, Calendar…) has
    // the SAME appId, `org.quickshell`, so the taskbar folded them into one
    // generic "Quickshell" task and never put Files on its pin. Their
    // titles are their names (AppWindow.titleText; Settings is "Settings"
    // or "Settings — <page>"), so the title's first part is the identity.
    function qsTitleKey(title) {
        var t = String(title || "").split(" — ")[0].split(" - ")[0].trim();
        return t.toLowerCase();
    }
    readonly property var qsIcons: ({
        "files": "nyxus-files", "notes": "nyxus-notes", "calendar": "nyxus-calendar",
        "weather": "nyxus-weather", "store": "nyxus-store", "media": "nyxus-media",
        "photos": "nyxus-viewer", "viewer": "nyxus-viewer", "reader": "nyxus-reader", "help": "nyxus-help",
        "brain": "nyxus-brain", "hardware": "nyxus-control", "clock": "nyxus-clock",
        "system monitor": "nyxus-sysmon-gtk", "calculator": "nyxus-calculator",
        "archive": "nyxus-archive",
        "screenshot": "nyxus-screenshot", "settings": "nyxus-settings",
        "text editor": "nyxus-editor", "mail": "nyxus-mail"
    })
    function qsIconFor(key) {
        return tasks.qsIcons[key] || ("nyxus-" + String(key).replace(/\s+/g, "-"));
    }

    function pinKeyForClass(cls) {
        cls = String(cls || "").toLowerCase();
        if (!cls)
            return "";
        for (var i = 0; i < pinned.length; i++) {
            var p = pinned[i];
            if (p.key === "settings") {
                if (cls === "org.quickshell")
                    return "settings";
                continue;
            }
            if (p.match.indexOf(cls) >= 0)
                return p.key;
            if (cls.indexOf(p.key) >= 0)
                return p.key;
        }
        return "";
    }

    // Theme files are `io.nyxus.notes.svg`. Compositor appIds are sometimes
    // just `Notes` or `nyxus-notes`. Prefer the .desktop icon, then the
    // io.nyxus.* name the ice glyphs actually ship under.
    function iconForToplevel(tl, de) {
        if (de && de.icon)
            return de.icon;
        var aid = String((tl && tl.appId) || "").toLowerCase();
        if (!aid)
            return "application-x-executable";
        if (aid.indexOf("io.nyxus.") === 0 || aid.indexOf("com.nyxus.") === 0)
            return aid;
        var tail = aid.split(".").pop();
        if (tail && tail !== aid)
            return "io.nyxus." + tail;
        return aid;
    }

    function _titleCase(s) {
        if (!s.length) return s;
        var base = s.split(".").pop().replace(/[-_]/g, " ");
        return base.charAt(0).toUpperCase() + base.slice(1);
    }

    function isQmlSettingsWindow(tl) {
        if (!tl) return false;
        var id = String(tl.appId || "").toLowerCase();
        if (id === "io.nyxus.settings")
            return false;
        if (id !== "org.quickshell")
            return false;
        var t = String(tl.title || "");
        return t === "" || t === "Settings"
            || t.indexOf("Settings — ") === 0
            || t.indexOf("Settings - ") === 0;
    }

    function isQmlSettings(entry) {
        if (!entry) return false;
        if (entry.key === "settings") return true;
        var x = String(entry.exec || "");
        if (x === "@settings" || x.indexOf("@settings") === 0)
            return true;
        // Leftover PATH names: still OPEN the QML window, never exec.
        return x.indexOf("nyxus-settings") !== -1
            || x.indexOf("nyxus_settings") !== -1
            || x.indexOf("io.nyxus.settings") !== -1;
    }

    // OPEN, never PATH `nyxus-settings`, never toggle, never minimise.
    function openQmlSettings() {
        Bus.openSettings("");
    }

    // Super+M: put the focused window away. No title-bar minimize button
    // (Hyprland has none). The window stays on the Row; click its icon to
    // raise it. Super+Shift+M is already logout — do not reuse that chord.
    //
    // Foreign-toplevel `minimized = true` is a no-op on this compositor
    // (probed 08-20: chromium stayed mapped on workspace 1). Hyprland's
    // `special:minimized` is the hide that actually works.
    function hyprForWindow(w) {
        if (!w)
            return null;
        var all = (Hyprland.toplevels && Hyprland.toplevels.values)
                  ? Hyprland.toplevels.values : [];
        var i;
        if (w.hyprAddress) {
            for (i = 0; i < all.length; i++)
                if (all[i].address === w.hyprAddress)
                    return all[i];
        }
        for (i = 0; i < all.length; i++) {
            if (all[i].wayland && all[i].wayland === w)
                return all[i];
        }
        var want = String(w.appId || "").toLowerCase();
        if (want) {
            for (i = 0; i < all.length; i++) {
                var ipc = all[i].lastIpcObject || {};
                if (String(ipc["class"] || "").toLowerCase() === want)
                    return all[i];
            }
        }
        return null;
    }

    // Quickshell's HyprlandToplevel.address carries no "0x"; Hyprland's
    // `address:` window matcher compares the literal "0x..." string.
    // Probed 08-22 on 0.55.4: "focuswindow address:55d7..." -> "No such
    // window found", "movetoworkspacesilent +0,address:55d7..." -> "ok"
    // but the window did not move. Every dispatch goes through here.
    function hyprAddr(a) {
        a = String(a || "");
        if (a && a.indexOf("0x") !== 0)
            a = "0x" + a;
        return a;
    }

    // Is this window put away on special:minimized? Live `workspace`
    // first (lastIpcObject does not stream, WIP-117), IPC snapshot second,
    // the Row's own flag last. Hyprland keeps a silently-moved window as
    // activewindow (probed 08-22), so "focused" does NOT mean "visible".
    function isMinimized(w) {
        if (!w)
            return false;
        var h = tasks.hyprForWindow(w);
        var name = "";
        if (h && h.workspace)
            name = String(h.workspace.name || "");
        if (!name && h && h.lastIpcObject && h.lastIpcObject.workspace) {
            var wo = h.lastIpcObject.workspace;
            name = (wo && typeof wo === "object") ? String(wo.name || "")
                                                   : String(wo || "");
        }
        if (name.indexOf("special:minimized") === 0)
            return true;
        return w.minimized === true;
    }

    function minimizeToplevel(w) {
        var h = tasks.hyprForWindow(w);
        var addr = tasks.hyprAddr(h ? h.address
                                    : (w && w.hyprAddress ? w.hyprAddress : ""));
        if (addr)
            HyprCompat.dispatch("movetoworkspacesilent special:minimized,address:" + addr);
        if (w && w.minimized !== undefined)
            w.minimized = true;
    }

    function raiseToplevel(w) {
        if (!w)
            return;
        if (w.minimized !== undefined)
            w.minimized = false;
        var h = tasks.hyprForWindow(w);
        var addr = tasks.hyprAddr((h && h.address) ? h.address
                                                   : String(w.hyprAddress || ""));
        if (addr) {
            HyprCompat.dispatch("movetoworkspacesilent +0,address:" + addr);
            HyprCompat.dispatch("focuswindow address:" + addr);
        }
        if (typeof w.activate === "function")
            w.activate();
    }

    // Super+M. Never dispatch without address: — that is a no-op when the
    // focused client is mapped but visible:0 under layers (TRK-972).
    // hyprctl activewindow is the same source that worked on tty1.
    Process {
        id: minActiveProc
        running: false
        command: ["hyprctl", "activewindow", "-j"]
        stdout: StdioCollector {
            id: minActiveOut
            onStreamFinished: tasks._minimizeByAddress(minActiveOut.text)
        }
    }

    function _minimizeByAddress(raw) {
        var addr = "";
        try {
            var j = JSON.parse(String(raw || ""));
            addr = String(j.address || "");
        } catch (e) {
            addr = "";
        }
        if (!addr) {
            var h = Hyprland.activeToplevel;
            addr = h ? String(h.address || "") : "";
        }
        if (!addr) {
            var all = (Hyprland.toplevels && Hyprland.toplevels.values)
                      ? Hyprland.toplevels.values : [];
            var bestId = 1e9;
            var i, ipc, fid;
            for (i = 0; i < all.length; i++) {
                ipc = all[i].lastIpcObject || {};
                fid = ipc.focusHistoryID;
                if (typeof fid !== "number")
                    continue;
                if (fid < bestId) {
                    bestId = fid;
                    addr = String(all[i].address || "");
                }
            }
        }
        addr = tasks.hyprAddr(addr);
        if (addr)
            HyprCompat.dispatch("movetoworkspacesilent special:minimized,address:" + addr);
        if (tasks.active && tasks.active.minimized !== undefined)
            tasks.active.minimized = true;
    }

    function minimizeActive() {
        minActiveProc.running = false;
        minActiveProc.running = true;
    }

    // One click, the three behaviours everybody already expects:
    //   not running        → launch it
    //   running, not yours → bring it to you
    //   running and yours  → put it away (or step to its next window)
    function activeEntry() {
        var es = entries;
        for (var i = 0; i < es.length; i++)
            if (es[i].focused)
                return es[i];
        return null;
    }

    function activate(entry) {
        if (isQmlSettings(entry)) {
            openQmlSettings();
            if (entry.running && entry.windows && entry.windows.length) {
                var w = entry.windows[0];
                for (var n = 0; n < entry.windows.length; n++)
                    if (!entry.windows[n].minimized) { w = entry.windows[n]; break; }
                tasks.raiseToplevel(w);
            }
            return;
        }
        if (!entry.running) {
            if (entry.exec) Quickshell.execDetached(["sh", "-c", tasks.doorExec(entry, entry.exec)]);
            return;
        }
        if (entry.focused) {
            if (entry.windows.length > 1) {
                var i = entry.windows.indexOf(active);
                tasks.raiseToplevel(entry.windows[(i + 1) % entry.windows.length]);
            } else if (tasks.isMinimized(entry.windows[0])) {
                // Super+M left it focused-but-hidden: the click must
                // bring it back, not put it away a second time.
                tasks.raiseToplevel(entry.windows[0]);
            } else {
                tasks.minimizeToplevel(entry.windows[0]);
            }
            return;
        }
        var w = entry.windows[0];
        for (var n = 0; n < entry.windows.length; n++)
            if (!entry.windows[n].minimized) { w = entry.windows[n]; break; }
        tasks.raiseToplevel(w);
    }

    // Middle-click: a new window, even when the app is already running. Both
    // Windows and macOS do this and people reach for it; it is also the only
    // safe extra action for a taskbar button, because nothing is destroyed.
    function launchNew(entry) {
        tasks.launchNewExec(entry);
    }

    // ══ PER-APP ACTIONS (right-click and the window list on the bar) ══════
    // Every action here is addressed to ONE window by its Hyprland ADDRESS,
    // never "the active window": the icon you click is the app you mean.
    function winAddr(w) {
        if (!w)
            return "";
        var h = tasks.hyprForWindow(w);
        return tasks.hyprAddr((h && h.address) ? h.address : String(w.hyprAddress || ""));
    }
    function winTitle(w) {
        var t = String((w && w.title) || "").trim();
        return t.length ? t : qsTr("(untitled)");
    }
    function closeWindow(w) {
        var addr = tasks.winAddr(w);
        if (addr)
            HyprCompat.dispatch("closewindow address:" + addr);
        else if (w && typeof w.close === "function")
            w.close();
    }
    function closeAllWindows(entry) {
        var ws = (entry && entry.windows) ? entry.windows.slice() : [];
        for (var i = 0; i < ws.length; i++)
            tasks.closeWindow(ws[i]);
    }
    function moveWindowToDesktop(w, id) {
        var addr = tasks.winAddr(w);
        if (addr)
            HyprCompat.dispatch("movetoworkspacesilent " + id + ",address:" + addr);
    }
    function entryAllMinimized(entry) {
        var ws = (entry && entry.windows) ? entry.windows : [];
        if (!ws.length)
            return false;
        for (var i = 0; i < ws.length; i++)
            if (!tasks.isMinimized(ws[i]))
                return false;
        return true;
    }
    // Desktops offered by "Move to desktop": 1-4 always, plus any other that
    // exists, up to the ten the Task View knows.
    function desktopIds() {
        var seen = {};
        var out = [];
        var i;
        for (i = 1; i <= 4; i++) { seen[i] = true; out.push(i); }
        var ws = (Hyprland.workspaces && Hyprland.workspaces.values)
                 ? Hyprland.workspaces.values : [];
        for (i = 0; i < ws.length; i++) {
            var id = ws[i].id;
            if (typeof id === "number" && id >= 1 && id <= 10 && !seen[id]) {
                seen[id] = true;
                out.push(id);
            }
        }
        out.sort(function (a, b) { return a - b; });
        return out;
    }

    // What to run for a "New window" / what to store when pinning. Pinned
    // entries carry `exec`; an unpinned running app is looked up from its
    // .desktop file, then falls back to its app id (what most launchers do).
    function execFor(entry) {
        if (!entry)
            return "";
        if (entry.exec)
            return entry.exec;
        var id = String(entry.appId || "");
        if (!id.length || id.indexOf("qs:") === 0)
            return "";
        var de = DesktopEntries.heuristicLookup(id);
        if (de && de.execString)
            return String(de.execString).replace(/%[a-zA-Z%]/g, "").replace(/\s+/g, " ").trim();
        return id.toLowerCase();
    }
    function launchNewExec(entry) {
        if (isQmlSettings(entry)) {
            openQmlSettings();
            return;
        }
        var ex = tasks.execFor(entry);
        if (ex)
            Quickshell.execDetached(["sh", "-c", tasks.doorExec(entry, ex)]);
    }
    // Q-011 / AUD-024: the shipped "Web" and "Terminal" pins open the user's chosen default
    // (Settings > Apps & defaults) through nyxus-default-app; the old program stays as the
    // fallback only when the helper is not installed (the helper is exec'd, so a failing
    // chosen app never starts a second one). A user's own pin is never rewritten.
    function doorExec(entry, ex) {
        var k = entry ? String(entry.key || "") : "";
        if (k === "browser" && ex === "chromium")
            return "command -v nyxus-default-app >/dev/null && exec nyxus-default-app browser; exec chromium";
        if (k === "terminal" && ex === "ghostty")
            return "command -v nyxus-default-app >/dev/null && exec nyxus-default-app terminal; exec ghostty";
        var file = tasks.pinnedFile(entry, ex);
        if (file)
            return tasks.openLine(file);
        return ex;
    }

    // The right-click menu for ONE app's icon. `ctx` = { x, y, screen } in the
    // same screen coordinates Menu.openAt takes, so a follow-up (the "close
    // all?" question, the desktop list) opens where the first menu was.
    function menuFor(entry, ctx) {
        var out = [];
        if (!entry)
            return out;
        var ws = entry.windows || [];
        var n = ws.length;
        var ex = tasks.execFor(entry);
        var c = ctx || { x: 0, y: 0, screen: null };
        var i;

        // its open windows: click focuses that one, the x closes it
        for (i = 0; i < n && i < 8; i++) {
            (function (w) {
                out.push({
                    label: tasks.winTitle(w),
                    check: tasks.active === w,
                    action: function () { tasks.raiseToplevel(w); },
                    trail: { glyph: "✕", tip: qsTr("Close"),
                             action: function () { tasks.closeWindow(w); } }
                });
            })(ws[i]);
        }
        if (n > 8)
            out.push({ label: qsTr("…and %1 more").arg(n - 8), enabled: false });
        if (n > 0)
            out.push({ separator: true });

        if (ex || tasks.isQmlSettings(entry))
            out.push({ label: n > 0 ? qsTr("New window") : qsTr("Open"),
                       action: function () { tasks.launchNewExec(entry); } });

        if (n > 0) {
            if (tasks.entryAllMinimized(entry))
                out.push({ label: n > 1 ? qsTr("Restore all") : qsTr("Restore"),
                           action: function () {
                               for (var a = 0; a < ws.length; a++)
                                   tasks.raiseToplevel(ws[a]);
                           } });
            else
                out.push({ label: n > 1 ? qsTr("Minimise all") : qsTr("Minimise"),
                           action: function () {
                               for (var a = 0; a < ws.length; a++)
                                   if (!tasks.isMinimized(ws[a]))
                                       tasks.minimizeToplevel(ws[a]);
                           } });
            if (n === 1)
                out.push({ label: qsTr("Close window"), danger: true, confirm: false, why: "closes-window",
                           action: function () { tasks.closeWindow(ws[0]); } });
            else
                out.push({ label: qsTr("Close all %1 windows…").arg(n), danger: true, confirm: false, why: "asks-itself",
                           action: function () {
                               // Redesign build phase: the question was a greyed row, and a menu no
                               // longer draws rows that cannot act (grammar 9c). It is the menu's
                               // header now, so the two answers still sit under what they answer.
                               Menu.openAt(c.x, c.y, [
                                   { label: qsTr("Yes, close them all"), danger: true, confirm: false, why: "closes-window",
                                     action: function () { tasks.closeAllWindows(entry); } },
                                   { label: qsTr("Cancel"), action: function () {} }
                               ], c.screen, qsTr("Close all %1 %2 windows?").arg(n).arg(entry.name));
                           } });
            // Redesign build phase: a real submenu (the menu has them now). It was a row with
            // "›" typed into its label that replaced the menu with a second one.
            out.push({ label: n > 1 ? qsTr("Move all to desktop") : qsTr("Move to desktop"),
                       items: (function () {
                           var ids = tasks.desktopIds();
                           var rows = [];
                           for (var d = 0; d < ids.length; d++)
                               (function (id) {
                                   rows.push({ label: qsTr("Desktop %1").arg(id),
                                               action: function () {
                                                   for (var a = 0; a < ws.length; a++)
                                                       tasks.moveWindowToDesktop(ws[a], id);
                                               } });
                               })(ids[d]);
                           return rows;
                       })() });
        }

        out.push({ separator: true, label: qsTr("Shortcuts") });

        var ix = tasks.pinIndex(entry.key);
        if (entry.pinned === true && ix >= 0) {
            out.push({ label: qsTr("Unpin from the bar"),
                       action: function () { tasks.unpinApp(entry.exec); } });
            out.push({ label: qsTr("Move left"), enabled: ix > 0,
                       action: function () { tasks.movePin(entry.key, -1); } });
            out.push({ label: qsTr("Move right"), enabled: ix < tasks.pinned.length - 1,
                       action: function () { tasks.movePin(entry.key, 1); } });
        } else if (ex) {
            var de = DesktopEntries.heuristicLookup(String(entry.appId || ""));
            out.push({ label: qsTr("Pin to the bar"),
                       action: function () {
                           tasks.pinApp(ex, (de && de.name) ? de.name : entry.name, entry.icon);
                       } });
        }
        if (ex)
            out.push({ label: qsTr("Add this app to the desktop"),
                       action: function () {
                           var file = tasks.pinnedFile(entry, ex);
                           Bus.addToDesktop(file ? tasks.oneLine(entry.name) : entry.name, file ? tasks.openEntry(file) : ex, entry.icon);
                       } });
        out.push({ separator: true });
        out.push({ label: qsTr("Taskbar settings…"),
                   action: function () { Bus.openSettings("dock"); } });
        return out;
    }

    // Left-click on an app with several windows: a short list, click = go
    // there, the x on a row closes just that window.
    function windowListFor(entry) {
        var out = [];
        var ws = (entry && entry.windows) ? entry.windows : [];
        for (var i = 0; i < ws.length && i < 12; i++)
            (function (w) {
                out.push({
                    label: tasks.winTitle(w),
                    check: tasks.active === w,
                    action: function () { tasks.raiseToplevel(w); },
                    trail: { glyph: "✕", tip: qsTr("Close"),
                             action: function () { tasks.closeWindow(w); } }
                });
            })(ws[i]);
        return out;
    }
    // True when a left-click should show the list instead of acting at once.
    function wantsWindowList(entry) {
        return !!entry && entry.running && !tasks.isQmlSettings(entry)
               && !!entry.windows && entry.windows.length > 1;
    }

    // What the Row shows under the pointer: the window's own title when there
    // is one, the app's name otherwise.
    function labelFor(entry) {
        if (entry.focused && active && active.title) return active.title;
        if (entry.windows.length === 1 && entry.windows[0].title)
            return entry.windows[0].title;
        if (entry.windows.length > 1)
            return entry.name + " · " + entry.windows.length + " windows";
        return entry.name;
    }
}
