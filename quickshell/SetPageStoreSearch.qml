pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Apps ▸ Find & install apps.   (to-do S2)
//
// ONE search box over everything the Store can install: the curated catalog
// (store-catalog.default.json, or the user's ~/.config/nyxus copy) first, then
// every package `pacman -Ss` knows, then Flatpak (`flatpak search`) when it is
// switched on under Store ▸ Sources. Each result says whether it is installed.
//
// Install goes through the SAME path the Store window uses — store-io.py
// `transaction install <source> <pkg>`, which runs pacman installs through the
// existing privileged pkg-helper (/usr/local/libexec/nyxus-pkg-helper under
// polkit's com.nyxus.pkg.manage). That is the Store's own install; this page
// adds no second installer and no terminal. The backend's live output streams
// in under the result, and the list is re-read when it finishes.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Find & install apps")
    blurb: qsTr("Search everything the Store can install, and install it from here.")

    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("store-io.py")).replace(/^file:\/\//, ""))
    readonly property bool includeAur: SettingsStore.boolValue("app_store_include_aur", false)
    readonly property bool includeFlatpak: SettingsStore.boolValue("app_store_include_flatpak", true)
    readonly property bool confirmInstall: SettingsStore.boolValue("app_store_confirm_install", true)

    property string query: ""
    property string ranQuery: ""
    property var res: null
    property bool searching: false
    property bool showAllPacman: false

    // one install at a time, like the Store
    property string busyKey: ""          // source + ":" + id
    property string armedKey: ""
    property string txLine: ""
    property string txResult: ""
    property bool txBad: false
    property string txKey: ""

    function flags() {
        return [page.includeAur ? "--aur" : "--no-aur", page.includeFlatpak ? "--flatpak" : "--no-flatpak"];
    }

    function search() {
        var q = page.query.trim();
        if (q === "") {
            page.res = null;
            page.ranQuery = "";
            return;
        }
        if (searchProc.running) {
            debounce.restart();
            return;
        }
        page.ranQuery = q;
        page.showAllPacman = false;
        searchProc.command = ["python3", page.io].concat(page.flags()).concat(["search", q]);
        searchProc.running = true;
    }

    Timer {
        id: debounce
        interval: 450
        onTriggered: page.search()
    }

    Process {
        id: searchProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.res = v && v.ok ? v : { ok: false, catalog: [], pacman: [], flatpak: [],
                                             notes: [qsTr("The search gave no readable answer")] };
            }
        }
        onRunningChanged: {
            page.searching = searchProc.running;
            // the box changed while we were searching: run the newer query
            if (!searchProc.running && page.query.trim() !== page.ranQuery && page.query.trim() !== "")
                debounce.restart();
        }
    }

    readonly property int totalFound: page.res
        ? page.res.catalog.length + (page.res.pacmanTotal || 0) + (page.res.flatpakTotal || 0) : 0

    function keyOf(app) { return (app.source || "pacman") + ":" + app.id; }

    function install(app) {
        if (txProc.running || app.installed)
            return;
        var k = page.keyOf(app);
        if (page.confirmInstall && page.armedKey !== k) {
            page.armedKey = k;
            disarm.restart();
            return;
        }
        page.armedKey = "";
        disarm.stop();
        page.busyKey = k;
        page.txKey = k;
        page.txLine = qsTr("Starting…");
        page.txResult = "";
        page.txBad = false;
        var cmd = ["python3", page.io].concat(page.flags())
                  .concat(["transaction", "install", app.source || "pacman"]);
        for (var i = 0; i < app.pkgs.length; ++i)
            cmd.push(app.pkgs[i]);
        txProc.command = cmd;
        txProc.running = true;
    }

    Timer {
        id: disarm
        interval: 4000
        onTriggered: page.armedKey = ""
    }

    Process {
        id: txProc
        running: false
        stdout: SplitParser {
            onRead: function (line) {
                var ev = null;
                try { ev = JSON.parse(line); } catch (e) { ev = null; }
                if (!ev)
                    return;
                if (ev.event === "line")
                    page.txLine = String(ev.text || "");
                else if (ev.event === "start")
                    page.txLine = qsTr("Running %1…").arg(String(ev.command || ""));
                else if (ev.event === "done") {
                    page.txBad = !ev.ok;
                    page.txResult = ev.ok ? qsTr("Installed.")
                                          : qsTr("Not installed: %1").arg(String(ev.error || (qsTr("error ") + ev.returncode)));
                }
            }
        }
        onRunningChanged: {
            if (!txProc.running) {
                page.busyKey = "";
                if (page.txResult === "") {
                    page.txBad = true;
                    page.txResult = qsTr("The install stopped without a result.");
                }
                page.search();   // fresh installed state
            }
        }
    }

    function sourceText(app) {
        if (app.source === "flatpak") return qsTr("Flatpak · %1").arg(app.repo || "flathub");
        if (app.source === "aur") return qsTr("AUR");
        return app.repo ? qsTr("Arch · %1").arg(app.repo) : qsTr("Arch");
    }

    component ResultRow: SetRow {
        id: rr
        required property var modelData
        readonly property var app: modelData
        readonly property string k: page.keyOf(modelData)
        icon: app.installed ? "check" : "box"
        // installed is a state, not a button (batch 5: a greyed "Installed" button); while another
        // install runs, the other Install buttons step aside instead of greying out
        chip: app.installed ? qsTr("Installed") : ""
        chipTone: "ok"
        title: app.name + (app.version ? "  " + app.version : "")
        sub: {
            var bits = [];
            if (app.summary) bits.push(app.summary);
            bits.push(page.sourceText(app));
            if (page.txKey === rr.k && (page.busyKey === rr.k || page.txResult !== ""))
                bits.push(page.busyKey === rr.k ? page.txLine : page.txResult);
            return bits.join(" · ");
        }

        // a Loader, not `visible`: a hidden button still counts in the row's trailing width
        Loader {
            active: !rr.app.installed && (page.busyKey === "" || page.busyKey === rr.k)
            sourceComponent: SetButton {
                text: page.armedKey === rr.k ? qsTr("Install %1?").arg(rr.app.name)
                      : qsTr("Install")
                icon: "dl"
                primary: page.armedKey === rr.k
                // armed ("Install <app>?") is a SELECTED state: SetButton draws every variant in one
                // style now, so `primary` alone no longer showed it; `checked` wears the chosen-segment paint
                checked: page.armedKey === rr.k
                tone: page.tone
                busy: page.busyKey === rr.k
                busyText: qsTr("Installing…")
                onClicked: page.install(rr.app)
            }
        }
    }

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "find"; artState: ({ n: page.ranQuery !== "" && page.res ? page.totalFound : 0 })
        heroTitle: page.busyKey !== "" ? qsTr("Installing") : page.searching ? qsTr("Searching…") : page.ranQuery !== "" && page.res ? (page.totalFound === 0 ? qsTr("Nothing found") : page.totalFound === 1 ? qsTr("1 app found") : qsTr("%1 apps found").arg(page.totalFound)) : qsTr("Find an app")
        heroSub: page.ranQuery !== "" ? qsTr("For “%1”").arg(page.ranQuery) : qsTr("Type a name, or what you want to do, in the search below")
        heroReads: [
            { label: qsTr("System"), value: qsTr("Always"), note: qsTr("searched first") },
            { label: qsTr("Flatpak"), value: page.includeFlatpak ? qsTr("On") : qsTr("Off"), note: page.includeFlatpak ? qsTr("searched too") : qsTr("not searched") },
            { label: qsTr("AUR"), value: page.includeAur ? qsTr("On") : qsTr("Off"), note: page.includeAur ? qsTr("searched too") : qsTr("not searched") } ]
        heroActions: Component { Flow { spacing: 8
            SetButton { text: qsTr("Open the Store"); icon: "bag"; onClicked: Bus.openStore() }
            SetButton { text: qsTr("Where it looks"); icon: "gear"; onClicked: Bus.openSettings("app-store") }
        } }
        label: qsTr("Search")
        status: page.busyKey !== "" ? qsTr("Installing") : (page.searching ? qsTr("Searching") : (page.ranQuery !== "" && page.res ? qsTr("%1 found").arg(page.totalFound) : qsTr("Ready")))
        level: page.txBad ? 1 : (page.searching || page.busyKey !== "" || page.ranQuery !== "" ? 0 : -1)
        live: qsTr("package sources")
        readouts: [
            { label: qsTr("Results"), value: page.ranQuery !== "" && page.res ? String(page.totalFound) : "—" },
            { label: qsTr("Picks"), value: page.ranQuery !== "" && page.res ? String(page.res.catalog.length) : "—" },
            { label: qsTr("AUR"), value: page.includeAur ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Flatpak"), value: page.includeFlatpak ? qsTr("On") : qsTr("Off") }
        ]
    }

    // ══ SEARCH ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Search")
        tone: page.tone
        note: qsTr("Installing asks for your password once, exactly like the Store. ")
              + qsTr("Sources and the confirmation follow the Store settings.")

        SetRow {
            icon: "search"
            title: page.searching ? qsTr("Searching…")
                   : page.res && page.ranQuery !== ""
                     ? qsTr("%1 results for “%2”")
                       .arg(page.res.catalog.length + (page.res.pacmanTotal || 0) + (page.res.flatpakTotal || 0))
                       .arg(page.ranQuery)
                   : qsTr("Find an app")
            sub: qsTr("System packages%1").arg(page.includeFlatpak ? qsTr(" and Flatpak") : "")
            SetField {
                implicitWidth: 320
                placeholder: qsTr("For example vlc, photo editor, steam")
                text: page.query
                onEdited: function (t) { page.query = t; debounce.restart(); }
                onAccepted: { debounce.stop(); page.search(); }
            }
        }
        SetRow {
            visible: page.res !== null && page.res.notes && page.res.notes.length > 0
            icon: "warn"
            title: qsTr("Some sources did not answer")
            sub: page.res && page.res.notes ? page.res.notes.join(" · ") : ""
        }
        SetRow {
            // Only a real answer from the search helper can say the package
            // helper is missing. When the search itself failed there is no
            // `helper` field at all, and this row used to claim the helper was
            // missing on a machine where it is installed.
            visible: page.res !== null && page.res.ok === true && !page.res.helper
            icon: "warn"
            title: qsTr("Installer missing")
            sub: qsTr("The Nyxus installer tool is missing, so a slower method is used")
        }
        SetRow {
            title: qsTr("Store settings")
            sub: qsTr("Sources, AUR, Flatpak and asking before installing")
            navigates: true
            onActivated: Bus.openSettings("app-store")
        }
    }

    // ══ RESULTS ════════════════════════════════════════════════════════
    SetCard {
        visible: page.res !== null && page.res.catalog.length > 0
        heading: qsTr("Store picks")
        tone: page.tone
        Repeater {
            model: page.res ? page.res.catalog : []
            delegate: ResultRow {}
        }
    }

    SetCard {
        visible: page.res !== null && page.res.pacman.length > 0
        heading: qsTr("System packages") + (page.res && page.res.pacmanTotal ? "  ·  " + page.res.pacmanTotal : "")
        tone: page.tone
        Repeater {
            model: page.res ? (page.showAllPacman ? page.res.pacman : page.res.pacman.slice(0, 12)) : []
            delegate: ResultRow {}
        }
        SetRow {
            visible: page.res !== null && !page.showAllPacman && page.res.pacman.length > 12
            title: qsTr("Show more")
            sub: page.res && page.res.pacmanTotal > page.res.pacman.length
                 ? qsTr("The best %1 of %2 · type more to narrow it").arg(page.res.pacman.length).arg(page.res.pacmanTotal)
                 : ""
            navigates: true
            onActivated: page.showAllPacman = true
        }
    }

    SetCard {
        visible: page.res !== null && page.includeFlatpak && page.ranQuery !== ""
        heading: qsTr("Flatpak") + (page.res && page.res.flatpakTotal ? "  ·  " + page.res.flatpakTotal : "")
        tone: page.tone
        Repeater {
            model: page.res ? page.res.flatpak : []
            delegate: ResultRow {}
        }
        SetRow {
            visible: page.res !== null && page.res.flatpak.length === 0
            title: qsTr("No Flatpak matches")
            sub: qsTr("Or the Flathub app list has not been downloaded yet")
        }
    }

    SetCard {
        visible: page.res !== null && page.ranQuery !== "" && !page.searching
                 && page.res.catalog.length === 0 && page.res.pacman.length === 0
                 && page.res.flatpak.length === 0
        tone: page.tone
        SetRow {
            icon: "search"
            title: qsTr("Nothing found")
            sub: qsTr("Try a shorter word, or what the app does, like “video editor”")
        }
    }
}
