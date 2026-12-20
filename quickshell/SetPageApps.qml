pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Apps & defaults.   MODULE 6.
//
// Backend: `xdg-mime query default` / `xdg-mime default`. Same handlers
// the same handlers the desktop already uses. This is the glass surface
// for the handful a person actually changes (browser, photos, mail,
// files). It is not the installed-package dump — that dump is what made
// first-open feel like too much. Uninstall stays in the package manager.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Apps & defaults")
    blurb: qsTr("Which app opens web pages, photos, mail, files and the terminal.")

    property var everyday: []
    property var media: []
    property var documents: []
    property bool probed: false
    // batch 5: a list that could not be READ (probeFailed) is not a change that went wrong
    // (lastFailed). Both used `lastFailed`, so opening the page on a machine where the helper
    // failed showed "Something went wrong updating a default." though nothing had been changed.
    property bool probeFailed: false
    property bool lastFailed: false

    readonly property var everydayIds: ["browser", "mail", "files", "terminal"]
    readonly property var mediaIds: ["photos", "video", "music"]
    readonly property var documentIds: ["pdf", "text"]

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        probe.running = true;
    }

    Component.onCompleted: probe.running = true

    // ── TRK-4300 · a role is a FAMILY of types, not one ─────────────────
    // Until 2026-11-20 each role set exactly one MIME type (Photos =
    // image/jpeg), so a PNG still opened in whatever had it before. The
    // probe and the write now live in settings-io.py next to this file:
    // `defaults-list` reports the handler of the role's primary type
    // (`xdg-mime query default`) plus how many of that app's family types
    // it already owns in mimeapps.list; `defaults-set ROLE APP` runs ONE
    // `xdg-mime default APP t1 t2 …` over every type the app declares in
    // the family (image/* for Photos, text/* minus text/html for Plain
    // text, …), then queries each type back and reports how many took.
    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))
    property string lastNote: ""
    property string probeNote: ""

    Process {
        id: probe
        running: false
        command: ["python3", page.io, "defaults-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v;
                try {
                    v = JSON.parse(String(this.text));
                } catch (e) {
                    page.probeFailed = true;
                    page.probed = true;
                    return;
                }
                if (!v.ok) {
                    page.probeFailed = true;
                    page.probeNote = String(v.error || "");
                    page.probed = true;
                    return;
                }
                page.probeFailed = false;
                page.probeNote = "";
                var rows = v.roles || [];
                var ev = [], me = [], doc = [];
                for (var i = 0; i < rows.length; ++i) {
                    var r = rows[i];
                    if (page.everydayIds.indexOf(r.id) >= 0)
                        ev.push(r);
                    else if (page.mediaIds.indexOf(r.id) >= 0)
                        me.push(r);
                    else
                        doc.push(r);
                }
                page.everyday = ev;
                page.media = me;
                page.documents = doc;
                page.probed = true;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    page.probeFailed = true;
            }
        }
    }

    Process {
        id: setter
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v) {
                    page.lastFailed = true;
                    page.lastNote = "";
                    return;
                }
                page.lastFailed = !v.ok;
                page.lastNote = v.ok
                    ? (v.role === "terminal" ? qsTr("%1 is now the default terminal.").arg(String(v.label))
                       : v.total === 1 ? qsTr("%1 now opens this type.").arg(String(v.label))
                                     : qsTr("%1 now opens all %2 types it supports here.")
                                           .arg(String(v.label)).arg(v.total))
                    : qsTr("Only %1 of %2 types changed: %3").arg(v.verified || 0)
                          .arg(v.total || 0).arg(String(v.error || ""));
            }
        }
        onRunningChanged: {
            if (!setter.running)
                probe.running = true;
        }
    }

    // Instrument figures, all read from the probe above.
    readonly property var allRoles: page.everyday.concat(page.media, page.documents)
    readonly property int rolesSet: {
        var n = 0;
        for (var i = 0; i < page.allRoles.length; ++i)
            if (page.allRoles[i].current && page.allRoles[i].current !== "")
                ++n;
        return n;
    }
    readonly property int rolesPartial: {
        var n = 0;
        for (var i = 0; i < page.allRoles.length; ++i) {
            var r = page.allRoles[i];
            if (r.current && r.current !== "" && r.total > 1 && r.covered < r.total)
                ++n;
        }
        return n;
    }
    function roleName(id) {
        for (var i = 0; i < page.allRoles.length; ++i) {
            var r = page.allRoles[i];
            if (r.id === id)
                return !r.current || r.current === "" ? "\u2014"
                    : (r.currentLabel && r.currentLabel !== "" ? String(r.currentLabel) : String(r.current).replace(".desktop", ""));
        }
        return "\u2014";
    }

    function setDefault(roleId, desktop) {
        if (setter.running || !desktop || !roleId)
            return;
        page.lastFailed = false;
        page.lastNote = "";
        setter.command = ["python3", page.io, "defaults-set", String(roleId), String(desktop)];
        setter.running = true;
    }

    // "Viewer · 9 of 9 image types" — who opens the role now, and how much of
    // the role it actually owns. A partial count is the cue to pick it again.
    function roleSub(r) {
        if (!r.current || r.current === "")
            return qsTr("No default set");
        var name = r.currentLabel !== "" ? r.currentLabel : r.current.replace(".desktop", "");
        if (r.total > 1)
            return qsTr("Opens with %1 · %2 of %3 types it supports").arg(name).arg(r.covered).arg(r.total);
        return qsTr("Opens with %1").arg(name);
    }

    SetInstGeneric {
        label: qsTr("Defaults")
        // the chip says what is wrong (batch 5: an amber "Check" that did not say what to check)
        status: !page.probed ? qsTr("Reading")
                : page.probeFailed ? qsTr("Unreadable")
                : page.lastFailed ? qsTr("Change failed")
                : (page.rolesPartial > 0 ? qsTr("%1 partial").arg(page.rolesPartial) : qsTr("Set"))
        level: !page.probed ? -1 : ((page.probeFailed || page.lastFailed || page.rolesPartial > 0) ? 1 : 0)
        live: qsTr("default apps")
        readouts: [
            { label: qsTr("Roles"), value: page.probed ? String(page.allRoles.length) : "—" },
            { label: qsTr("Set"), value: page.probed ? String(page.rolesSet) : "—", level: page.probed && page.rolesSet < page.allRoles.length ? 1 : 0 },
            { label: qsTr("Browser"), value: page.roleName("browser") },
            { label: qsTr("Files"), value: page.roleName("files") }
        ]
        // ── settings-hub-1211: the apps you really open things with, on the plinth ──
        artItem: Component { Item { Grid {
            anchors.centerIn: parent; columns: 2; spacing: Theme.s4
            Repeater { model: page.heroApps; delegate: SetAppIcon { required property var modelData; icon: String(modelData.icon || ""); name: String(modelData.name || ""); size: 44 } }
        } } }
        heroTitle: qsTr("%1 apps").arg(page.installed.length)
        heroSub: !page.probed ? qsTr("Reading what opens what…") : page.probeFailed ? qsTr("The list of default apps could not be read; everything still opens as it did") : qsTr("Installed on this computer, and what opens each kind of file")
        heroReads: [
            { label: qsTr("Default apps"), value: page.probed && page.allRoles.length > 0 ? page.rolesSet + "/" + page.allRoles.length : "", pips: page.allRoles.length, pipsOn: page.rolesSet, hot: page.probed && page.allRoles.length > 0 && page.rolesSet < page.allRoles.length, hotText: qsTr("SET"), note: !page.probed ? qsTr("Reading…") : page.allRoles.length > 0 && page.rolesSet < page.allRoles.length ? (page.allRoles.length - page.rolesSet === 1 ? qsTr("1 kind has no app") : qsTr("%1 kinds have no app").arg(page.allRoles.length - page.rolesSet)) : page.rolesPartial > 0 ? qsTr("%1 only open some types").arg(page.rolesPartial) : page.allRoles.length > 0 ? qsTr("Every kind has an app") : qsTr("Not readable") },
            { label: qsTr("Browser"), value: page.roleName("browser") === "—" ? "" : page.roleName("browser"), words: true, note: qsTr("opens links") },
            { label: qsTr("Files"), value: page.roleName("files") === "—" ? "" : page.roleName("files"), words: true, note: qsTr("opens folders") } ]
        heroActions: Component { Flow { spacing: 8
            SetButton { text: qsTr("Find & install apps"); icon: "search"; onClicked: Bus.openSettings("store-search") }
            SetButton { text: qsTr("Startup apps"); icon: "rocket"; onClicked: Bus.openSettings("startup") }
            SetButton { text: qsTr("Open the Store"); icon: "apps"; onClicked: Bus.openStore() }
        } }
    }
    // every app with a place in Start (the same list Start reads), A to Z
    readonly property var installed: {
        var a = DesktopEntries.applications ? DesktopEntries.applications.values : [], out = [];
        for (var i = 0; i < a.length; i++) if (a[i] && !a[i].noDisplay && String(a[i].name || "") !== "") out.push(a[i]);
        return out.sort(function (x, y) { return String(x.name).localeCompare(String(y.name)); });
    }
    readonly property var heroApps: {
        var ids = ["browser", "files", "terminal", "photos", "mail", "text"], out = [], r = page.allRoles;
        for (var i = 0; i < ids.length && out.length < 4; i++) for (var j = 0; j < r.length; j++) if (r[j].id === ids[i] && r[j].current) {
            var want = String(r[j].current).replace(/\.desktop$/, "");
            for (var k = 0; k < page.installed.length; k++) if (String(page.installed[k].id) === want) { if (out.indexOf(page.installed[k]) < 0) out.push(page.installed[k]); break; }
        }
        for (var n = 0; n < page.installed.length && out.length < 4; n++) if (out.indexOf(page.installed[n]) < 0) out.push(page.installed[n]);
        return out;
    }
    property string appQuery: ""
    property bool appAll: false
    readonly property var appHits: {
        var q = page.appQuery.trim().toLowerCase();
        return q === "" ? page.installed : page.installed.filter(function (a) { return (String(a.name) + " " + String(a.genericName || "") + " " + String(a.comment || "")).toLowerCase().indexOf(q) >= 0; });
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetCard {
            heading: qsTr("Installed apps")
            summary: page.appQuery !== "" ? qsTr("%1 found").arg(page.appHits.length) : ""
            SetRow { icon: "search"; title: qsTr("Find an app"); sub: qsTr("By name, or by what it does")
                SetField { width: 240; placeholder: qsTr("Search %1 apps").arg(page.installed.length); onTextChanged: page.appQuery = text } }
            Repeater {
                model: page.appAll || page.appQuery !== "" ? page.appHits.slice(0, 60) : page.appHits.slice(0, 8)
                delegate: SetRow {
                    id: ar
                    required property var modelData
                    title: String(ar.modelData.name)
                    sub: String(ar.modelData.comment || ar.modelData.genericName || "")
                    lead: SetAppIcon { anchors.centerIn: parent; size: 32; icon: String(ar.modelData.icon || ""); name: String(ar.modelData.name) }
                    menuRows: [{ label: qsTr("Open the app"), action: function () { ar.modelData.execute(); } }, { label: qsTr("Look it up in the Store"), action: function () { Bus.openSettings("store-search"); } }]
                    SetButton { text: qsTr("Open"); onClicked: ar.modelData.execute() }
                }
            }
            SetRow { available: page.appHits.length === 0; icon: "search"; title: qsTr("No app called that"); sub: qsTr("It may still be in the Store"); navigates: true; onActivated: Bus.openSettings("store-search") }
            SetRow { available: page.appQuery === "" && page.installed.length > 8; icon: "list"; title: page.appAll ? qsTr("Show fewer") : qsTr("Show all %1 apps").arg(page.installed.length); sub: ""; navigates: true; chevron: false; onActivated: page.appAll = !page.appAll }
        }
    }

    SetCard {
        heading: qsTr("Everyday")
        tone: page.tone
        note: qsTr("Folders open in Files. Choosing an app here sets it for every kind of file it can open, not just one. The terminal is the one Super+Return, the taskbar and Open terminal here start.")

        Repeater {
            model: page.everyday
            delegate: SetRow {
                id: ev
                required property var modelData
                title: ev.modelData.title
                sub: page.roleSub(ev.modelData)

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: ev.modelData.current
                    options: ev.modelData.options
                    emptyText: qsTr("Unavailable")
                    onChosen: function (v) {
                        page.setDefault(ev.modelData.id, v);
                    }
                }
            }
        }

        SetRow {
            visible: page.probed && page.everyday.length === 0
            icon: "warn"
            title: qsTr("The default apps could not be read")
            sub: page.probeNote !== "" ? page.probeNote
                 : qsTr("The helper that lists them gave no answer · Settings asks again when it reopens")
        }
    }

    // batch 5: a section whose list is empty is not drawn (it was an empty section that still took
    // its share of the page's spacing: two of them left a ~100 px hole under Everyday)
    SetCard {
        heading: qsTr("Photos & media")
        visible: page.media.length > 0
        tone: page.tone
        note: qsTr("Music opens in Media and photos open in Photos. The bar popup is unchanged.")

        Repeater {
            model: page.media
            delegate: SetRow {
                id: md
                required property var modelData
                title: md.modelData.title
                sub: page.roleSub(md.modelData)

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: md.modelData.current
                    options: md.modelData.options
                    emptyText: qsTr("Unavailable")
                    onChosen: function (v) {
                        page.setDefault(md.modelData.id, v);
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Documents")
        visible: page.documents.length > 0
        tone: page.tone
        note: qsTr("Plain text opens in Notes and PDFs open in Reader.")

        Repeater {
            model: page.documents
            delegate: SetRow {
                id: dc
                required property var modelData
                title: dc.modelData.title
                sub: page.roleSub(dc.modelData)

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: dc.modelData.current
                    options: dc.modelData.options
                    emptyText: qsTr("Unavailable")
                    onChosen: function (v) {
                        page.setDefault(dc.modelData.id, v);
                    }
                }
            }
        }
    }

    // only after a change was made: what it did, or what went wrong
    SetCard {
        heading: qsTr("Last change")
        tone: page.tone
        visible: page.lastNote !== "" || page.lastFailed

        SetRow {
            icon: page.lastFailed ? "warn" : "check"
            title: page.lastFailed ? qsTr("The change did not fully take") : qsTr("Default changed")
            sub: page.lastNote !== "" ? page.lastNote
                                      : qsTr("The change gave no readable answer · the list above shows what is set now")
        }
    }

    SetCard {
        heading: qsTr("Starting with the desktop")
        tone: page.tone

        SetRow {
            icon: "rocket"
            title: qsTr("Startup apps")
            sub: qsTr("What opens by itself when you sign in")
            navigates: true
            onActivated: Bus.openSettings("startup")
        }
    }
}
