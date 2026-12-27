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
    property string answerFor: ""       // the words `res` is the answer to (T-0243)
    // a source that did not answer has no number: its 0 is not "no match"
    readonly property bool searchBad: page.res !== null && page.res.ok === false
    function sourceBad(k) { return page.searchBad || !!(page.res && page.res.failed && page.res.failed[k]); }
    // "installed" is known of a source only when its own list could be read; without it Install stays away
    function stateKnown(app) { return page.res !== null && !(app.source === "flatpak" ? page.res.flatpakError : page.res.installedError); }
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
        page.answerFor = page.res && page.answerFor === q ? q : "";      // the answer on show is to the question before, until this one's is in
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
                page.answerFor = page.ranQuery;
                page.res = v && v.ok && Array.isArray(v.catalog) && Array.isArray(v.pacman) && Array.isArray(v.flatpak) ? v : { ok: false, catalog: [], pacman: [], flatpak: [],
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

    function many(n) { return Number(n).toLocaleString(Qt.locale(), "f", 0); }
    readonly property int totalFound: page.res
        ? page.res.catalog.length + (page.res.pacmanTotal || 0) + (page.res.flatpakTotal || 0) + page.aurFound : 0
    // T-0122: the search has always asked the AUR too (when it is on), and the page showed none of what came back: a
    // name only the AUR has read "Nothing found". An AUR build has to be reviewed first, which only the Store can show,
    // so the matches are counted here and opened there.
    readonly property int aurFound: page.res && page.includeAur ? (page.res.aurTotal || 0) : 0

    function keyOf(app) { return (app.source || "pacman") + ":" + app.id; }

    function install(app) {
        if (txProc.running || app.installed || !page.stateKnown(app))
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
                page.pastReload();
            }
        }
    }

    // ══ WHAT WAS INSTALLED LATELY (T-0243) ═ the package log (and Flatpak's own), as store-io.py `history` reads them for
    // the Store's own History page. Updates are changes too, and ten days of them can be hundreds, so the
    // newest 5000 are asked for: before the oldest of a full list nothing is known.   "" | ok | bad
    property string pastState: ""
    property string pastWhy: ""
    property var past: []
    property real pastFrom: NaN          // seconds; NaN: the whole log is in the answer
    readonly property int daySpan: 14
    readonly property int pastLimit: 5000
    readonly property int pastRows: page.res !== null ? 4 : Math.max(4, Math.min(20, Math.floor((page.height - 788) / 56)))
    function pastReload() { if (!pastProc.running) pastProc.running = true; }
    Component.onCompleted: page.pastReload()
    onReshown: { page.nowMs = Date.now(); page.pastReload(); }
    Process {
        id: pastProc
        running: false
        command: ["python3", page.io, "history", String(page.pastLimit)]
        stdout: StdioCollector { id: pastOut }
        onExited: function (code) {
            var v = null;
            try { v = JSON.parse(String(pastOut.text)); } catch (e) { v = null; }
            var good = code === 0 && v !== null && v.ok === true && Array.isArray(v.events);
            var ev = good ? v.events : [];
            page.past = ev.filter(function (e) { return e && e.kind === "installed" && Number(e.ts) > 0; });
            page.pastFrom = ev.length >= page.pastLimit ? Number(ev[ev.length - 1].ts) : NaN;
            page.pastWhy = good ? (v.flatpakError ? qsTr("Flatpak's own record could not be read, so its apps are missing here") : "") : qsTr("The package log did not open");
            page.pastState = good ? "ok" : "bad";
        }
    }
    function dayOf(s) { var d = new Date(s * 1000); return Math.round(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000); }
    // the moment the page speaks from (T-0243): "Yesterday", "3 h ago" and the fourteen days are said against it, never against
    // the moment they were written. It moves on with each minute, so the first one of a new day too, and when the page is shown again.
    property real nowMs: Date.now()
    readonly property int dayNow: page.dayOf(page.nowMs / 1000)
    SystemClock { id: minute; precision: SystemClock.Minutes; onDateChanged: page.nowMs = Math.max(Date.now(), minute.date.getTime()) }
    function dateOf(day) { var d = new Date(day * 86400000); return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()); }     // dayOf, the other way round
    readonly property var pastDays: {
        var today = page.dayNow, from = isNaN(page.pastFrom) ? 0 : page.dayOf(page.pastFrom), out = [];
        for (var i = page.daySpan - 1; i >= 0; --i) {
            var at = page.dateOf(today - i);
            out.push({ n: 0, dom: at.getDate(), known: today - i >= from });
        }
        page.past.forEach(function (e) { var back = today - page.dayOf(e.ts); if (back >= 0 && back < page.daySpan) out[page.daySpan - 1 - back].n++; });
        return out;
    }
    readonly property int pastCount: page.pastDays.reduce(function (n, d) { return n + d.n; }, 0)
    readonly property int pastKnown: page.pastDays.reduce(function (n, d) { return n + (d.known ? 1 : 0); }, 0)
    function whenOf(s) {
        var d = new Date(s * 1000), back = page.dayNow - page.dayOf(s), t = Qt.formatTime(d, Prefs.timeFmt);
        return back === 0 ? t : back === 1 ? qsTr("Yesterday") + " " + t : Qt.formatDate(d, "MMM d") + ", " + t;
    }
    component Days: Item {
        id: days
        property var list: []
        readonly property int most: { var m = 1; days.list.forEach(function (d) { m = Math.max(m, d.n); }); return m; }
        readonly property int tall: 56
        readonly property real cell: days.width / Math.max(1, days.list.length)
        implicitHeight: days.tall + Theme.s3 + Theme.tMicro + Theme.s2
        Accessible.role: Accessible.StaticText
        SetHero.Rule { y: days.tall; width: parent.width; strength: 0.4 }
        Repeater {
            model: days.list
            delegate: Item {
                id: day
                required property var modelData
                required property int index
                x: day.index * days.cell; width: days.cell; height: days.implicitHeight
                SetHero.Bar {
                    visible: day.modelData.n > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(Theme.s3, Math.min(Theme.s6, Math.round(days.cell * 0.34)))
                    height: Math.round(Theme.s4 + (days.tall - Theme.s4 - Theme.s2) * Math.sqrt(day.modelData.n / days.most))
                    y: days.tall - height
                }
                Rectangle {
                    visible: day.modelData.n === 0 && day.modelData.known
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall - height; width: Theme.s2; height: Theme.s2; radius: width / 2
                    color: Theme.swaClear; border.width: 1; border.color: Theme.soften(Theme.swaW, 0.28)
                }
                SetHero.Tag {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall + Theme.s3
                    text: String(day.modelData.dom); on: day.index === days.list.length - 1
                    opacity: day.modelData.known ? 1 : 0.4
                }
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
        icon: "box"      // T-0166: a package is a package, installed or not (the chip says which)
        // installed is a state, not a button (batch 5: a greyed "Installed" button); while another
        // install runs, the other Install buttons step aside instead of greying out
        readonly property bool sure: page.stateKnown(modelData)
        chip: app.installed ? qsTr("Installed") : rr.sure ? "" : qsTr("Not known")
        chipTone: app.installed ? "ok" : "dim"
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
            active: !rr.app.installed && rr.sure && (page.busyKey === "" || page.busyKey === rr.k)
            sourceComponent: rr.app.source === "aur" ? toStore : installHere
        }
        Component {
            id: toStore
            SetButton { text: qsTr("Open the Store"); icon: "bag"; onClicked: Bus.openStore() }
        }
        Component {
            id: installHere
            SetButton {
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

    ownStage: true

    // ══ WHERE THE SEARCH LOOKS (T-0146): what the page opens on ══════════════════════════════════
    // One search, four places, in the order the Store asks them: its own picks, the system's packages, Flatpak, the AUR.
    // Each place says whether it is asked at all and, once a search has answered, how many matches it gave; the picks
    // that matched stand under them as the apps they are, each in its own colour. Before a search every count is a dash:
    // nothing is made up. It is the answer the page already holds; the stage asks nothing itself.
    readonly property bool answered: page.ranQuery !== "" && page.res !== null && page.res.ok !== false && (!page.searching || page.answerFor === page.ranQuery)
    readonly property int foundPicks: page.answered ? page.res.catalog.length : -1
    readonly property int foundSystem: page.answered && !page.sourceBad("pacman") ? (page.res.pacmanTotal || page.res.pacman.length) : -1
    readonly property int foundFlatpak: page.answered && page.includeFlatpak && !page.sourceBad("flatpak") ? (page.res.flatpakTotal || page.res.flatpak.length) : -1
    readonly property int foundAur: page.answered && page.includeAur && !page.sourceBad("aur") ? page.aurFound : -1
    readonly property int foundMost: Math.max(1, page.foundPicks, page.foundSystem, page.foundFlatpak, page.foundAur)
    readonly property bool silentSources: page.res !== null && !!page.res.notes && page.res.notes.length > 0
    component Stop: ColumnLayout {
        id: stop
        property string name: ""
        property string says: ""
        property int found: -1
        property bool asked: true
        Layout.fillWidth: true
        Layout.preferredWidth: 10
        spacing: Theme.s2
        opacity: stop.asked ? 1 : 0.5
        Accessible.role: Accessible.StaticText
        Accessible.name: stop.name + ": " + (stop.found >= 0 ? qsTr("%1 found").arg(page.many(stop.found)) + ", " : "") + stop.says
        SetHero.Tag { Layout.fillWidth: true; text: stop.name; on: stop.asked }
        SetHero.Figure { px: Theme.typePx(32); value: stop.found >= 0 ? page.many(stop.found) : ""; hot: false }
        SetHero.Meter { Layout.fillWidth: true; Layout.rightMargin: Theme.s6; thick: 2; value: stop.found >= 0 ? stop.found / page.foundMost : -1; tone: stop.found > 0 ? "ok" : "" }
        Text {
            Layout.fillWidth: true
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: stop.says
            color: Theme.swLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
    }
    // the tool's own words are for a terminal: the known ones are said plainly, the rest is shown as it came
    function noteText(n) {
        n = String(n || "");
        if (/^pacman (failed|could not|did not)/.test(n)) return qsTr("The system's packages could not be searched");
        if (/^flatpak (failed|could not|did not)/.test(n)) return qsTr("Flatpak could not be searched");
        if (/^AUR: \S+ (failed|could not|did not)/.test(n)) return qsTr("The AUR could not be searched");
        return n;
    }
    // a name somebody else wrote, cut to what a pill can hold (the page's own rows show it whole)
    function brief(s) { s = String(s || ""); return s.length > 34 ? s.slice(0, 33) + "\u2026" : s; }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Find & install apps")
            tone: page.txBad && page.txResult !== "" ? "bad" : page.silentSources ? "warn" : page.searching || page.busyKey !== "" || (page.answered && page.totalFound > 0) ? "ok" : "dim"
            SetHero.Words {
                tone: stage.tone
                // what is wrong comes first: an install that failed, then a source that did not answer
                title: page.busyKey !== "" ? qsTr("Installing") : page.txBad && page.txResult !== "" ? qsTr("Not installed")
                     : page.searching ? qsTr("Searching…") : page.searchBad ? qsTr("The search did not work") : page.silentSources ? qsTr("Some sources did not answer")
                     : page.answered ? (page.totalFound === 0 ? qsTr("Nothing found") : page.totalFound === 1 ? qsTr("1 app found") : qsTr("%1 apps found").arg(page.many(page.totalFound))) : qsTr("Find an app")
                sub: page.busyKey !== "" ? page.txLine : page.txBad && page.txResult !== "" ? page.txResult
                   : page.silentSources && !page.searching ? page.res.notes.map(page.noteText).join(" \u00b7 ")
                   : page.ranQuery !== "" ? qsTr("For “%1”").arg(page.ranQuery) : qsTr("Type a name, or what you want to do, in the search below")
            }
            // the four places, in the order they are asked
            GridLayout {
                Layout.fillWidth: true
                columns: stage.wide ? 4 : 2
                columnSpacing: Theme.s6
                rowSpacing: Theme.s5
                Stop { name: qsTr("Store picks"); found: page.foundPicks; says: qsTr("searched first") }
                Stop { name: qsTr("System packages"); found: page.foundSystem; says: page.res && !page.searching && page.sourceBad("pacman") ? qsTr("did not answer") : qsTr("Always") }
                Stop { name: qsTr("Flatpak"); asked: page.includeFlatpak; found: page.foundFlatpak; says: page.res && !page.searching && page.includeFlatpak && page.sourceBad("flatpak") ? qsTr("did not answer") : page.includeFlatpak ? qsTr("searched too") : qsTr("not searched") }
                Stop { name: qsTr("AUR"); asked: page.includeAur; found: page.foundAur; says: page.res && !page.searching && page.includeAur && page.sourceBad("aur") ? qsTr("did not answer") : page.includeAur ? qsTr("searched too") : qsTr("not searched") }
            }
            // the picks that matched, as the apps they are
            Flow {
                visible: page.answered && page.res.catalog.length > 0
                Layout.fillWidth: true
                spacing: Theme.s6
                Repeater {
                    model: page.answered ? page.res.catalog.slice(0, stage.wide ? 6 : 4) : []
                    delegate: Row {
                        id: pick
                        required property var modelData
                        spacing: Theme.s4
                        Accessible.role: Accessible.StaticText
                        Accessible.name: String(pick.modelData.name || "") + (pick.modelData.installed ? ", " + qsTr("Installed") : "")
                        SetHero.Mark { size: 36; icon: String(pick.modelData.icon || ""); name: String(pick.modelData.name || ""); Accessible.ignored: true }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: String(pick.modelData.name || "")
                                color: Theme.swText
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                            }
                            SetHero.Tag { visible: pick.modelData.installed === true; text: qsTr("Installed"); ink: Theme.swaOkMi }
                        }
                    }
                }
            }
            // the pills and what stands beside them share a row only while the widest pill fits there: a longer
            // language or larger text puts the actions on a row of their own, and no pill runs under them
            GridLayout {
                id: foot
                Layout.fillWidth: true
                readonly property real widest: {
                    let m = 0;
                    for (let i = 0; i < pills.children.length; ++i)
                        if (pills.children[i].visible) m = Math.max(m, pills.children[i].implicitWidth);
                    return m;
                }
                columns: acts.implicitWidth + foot.widest + Theme.s5 <= foot.width ? 2 : 1
                columnSpacing: Theme.s5
                rowSpacing: Theme.s4
                Flow {
                    id: pills
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    SetHero.Pill { label: qsTr("Search"); value: page.ranQuery !== "" ? page.brief(page.ranQuery) : qsTr("Find an app"); go: function () { page.reveal(searchCard); } }
                    SetHero.Pill { label: qsTr("Asks first"); value: page.confirmInstall ? qsTr("before it installs") : qsTr("installs on one click"); go: function () { Bus.openSettings("app-store"); } }
                }
                RowLayout {
                    id: acts
                    Layout.alignment: Qt.AlignVCenter | (foot.columns === 2 ? Qt.AlignRight : Qt.AlignLeft)
                    spacing: Theme.s5
                    // the Store itself, in its own colour
                    SetHero.Mark { Layout.alignment: Qt.AlignVCenter; Layout.rightMargin: Theme.s3; icon: "nyxus-store"; name: qsTr("Store"); visible: stage.wide }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Open the Store"); icon: "bag"; onClicked: Bus.openStore() }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Where it looks"); icon: "gear"; onClicked: Bus.openSettings("app-store") }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Search")
        status: page.busyKey !== "" ? qsTr("Installing") : (page.searching ? qsTr("Searching") : page.searchBad ? qsTr("No answer") : (page.ranQuery !== "" && page.res ? qsTr("%1 found").arg(page.many(page.totalFound)) : qsTr("Ready")))
        level: page.txBad ? 1 : (page.searching || page.busyKey !== "" || page.ranQuery !== "" ? 0 : -1)
        live: qsTr("package sources")
        readouts: [
            { label: qsTr("Results"), value: page.answered ? page.many(page.totalFound) : "—" },
            { label: qsTr("Picks"), value: page.answered ? String(page.res.catalog.length) : "—" },
            { label: qsTr("AUR"), value: page.includeAur ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Flatpak"), value: page.includeFlatpak ? qsTr("On") : qsTr("Off") }
        ]
    }

    // ══ SEARCH ═════════════════════════════════════════════════════════
    SetCard {
        id: searchCard
        heading: qsTr("Search")
        tone: page.tone
        note: qsTr("Installing asks for your password once, exactly like the Store. ")
              + qsTr("Sources and the confirmation follow the Store settings.")

        SetRow {
            icon: "search"
            title: page.searching ? qsTr("Searching…")
                   : page.searchBad ? qsTr("The search did not work")
                   : page.res && page.ranQuery !== ""
                     ? qsTr("%1 results for “%2”")
                       .arg(page.many(page.totalFound))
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
            title: page.searchBad ? qsTr("Whether there is such an app is not known") : qsTr("Some sources did not answer")
            sub: page.res && page.res.notes ? page.res.notes.map(page.noteText).join(" · ") : ""
            Loader {
                active: page.res !== null && page.ranQuery !== ""; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: page.searching; onClicked: page.search() }
            }
        }
        SetRow {
            visible: page.res !== null && page.res.ok === true && !!(page.res.installedError || page.res.flatpakError)
            icon: "warn"
            title: qsTr("What is installed already is not known")
            sub: qsTr("The list of installed apps could not be read · nothing is installed from here until it can")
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
        heading: qsTr("System packages") + (page.res && page.res.pacmanTotal ? "  ·  " + page.many(page.res.pacmanTotal) : "")
        tone: page.tone
        Repeater {
            model: page.res ? (page.showAllPacman ? page.res.pacman : page.res.pacman.slice(0, 12)) : []
            delegate: ResultRow {}
        }
        SetRow {
            visible: page.res !== null && !page.showAllPacman && page.res.pacman.length > 12
            title: qsTr("Show more")
            sub: page.res && page.res.pacmanTotal > page.res.pacman.length
                 ? qsTr("The best %1 of %2 · type more to narrow it").arg(page.res.pacman.length).arg(page.many(page.res.pacmanTotal))
                 : ""
            navigates: true
            onActivated: page.showAllPacman = true
        }
    }

    SetCard {
        visible: page.res !== null && page.includeFlatpak && page.ranQuery !== ""
        heading: qsTr("Flatpak") + (page.res && page.res.flatpakTotal ? "  ·  " + page.many(page.res.flatpakTotal) : "")
        tone: page.tone
        Repeater {
            model: page.res ? page.res.flatpak : []
            delegate: ResultRow {}
        }
        SetRow {
            visible: page.res !== null && page.res.flatpak.length === 0
            title: page.sourceBad("flatpak") ? qsTr("Flatpak did not answer") : qsTr("No Flatpak matches")
            sub: page.sourceBad("flatpak") ? qsTr("Whether it has a match is not known") : page.res && page.res.flathubCatalog !== false ? qsTr("Its app list was searched") : qsTr("Or the Flathub app list has not been downloaded yet")
        }
    }

    SetCard {
        visible: page.aurFound > 0
        heading: qsTr("AUR") + "  ·  " + page.many(page.aurFound)
        tone: page.tone
        SetRow {
            icon: "bag"
            title: page.aurFound === 1 ? qsTr("1 match in the AUR") : qsTr("%1 matches in the AUR").arg(page.many(page.aurFound))
            sub: qsTr("Open the Store to review and install it")
            navigates: true
            onActivated: Bus.openStore()
        }
    }

    SetCard {
        visible: page.res !== null && page.ranQuery !== "" && !page.searching
                 && page.res.catalog.length === 0 && page.res.pacman.length === 0
                 && page.res.flatpak.length === 0 && page.aurFound === 0
                 && !page.searchBad && !page.silentSources
        tone: page.tone
        SetRow {
            icon: "search"
            title: qsTr("Nothing found")
            sub: qsTr("Try a shorter word, or what the app does, like “video editor”")
        }
    }

    // ══ INSTALLED LATELY (T-0243) ══════════════════════════════════════
    SetCard {
        id: pastCard
        heading: qsTr("Installed lately")
        tone: page.tone
        summary: page.pastState === "bad" ? qsTr("Not known") : page.pastState === "ok" ? (page.pastKnown === 1 ? qsTr("today") : qsTr("last %1 days").arg(page.pastKnown)) : ""
        note: qsTr("From this computer's own package log. Updates are not counted, only what was put on new.")
        SetRow {
            visible: page.pastState !== "ok" || page.past.length === 0 || page.pastWhy !== ""
            icon: page.pastState === "bad" ? "warn" : "history"
            title: page.pastState === "" ? qsTr("Reading…") : page.pastState === "bad" ? qsTr("What was installed could not be read") : page.pastWhy !== "" ? qsTr("Part of it is missing") : qsTr("Nothing new in the package log")
            sub: page.pastWhy
            Loader {
                active: page.pastState === "bad"; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: pastProc.running; onClicked: page.pastReload() }
            }
        }
        Item {
            visible: page.pastState === "ok" && page.past.length > 0
            Layout.fillWidth: true
            implicitHeight: pastRow.implicitHeight + 2 * Theme.s6
            RowLayout {
                id: pastRow
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s6 }
                spacing: Theme.s8
                SetHero.Figure {
                    Layout.alignment: Qt.AlignVCenter
                    px: Theme.typePx(40)
                    value: page.many(page.pastCount)
                    unit: page.pastCount === 1 ? qsTr("package") : qsTr("packages")
                    caption: qsTr("put on new")
                }
                Days {
                    Layout.fillWidth: true
                    list: page.pastDays
                    Accessible.name: qsTr("%1 packages installed in the last %2 days").arg(page.many(page.pastCount)).arg(page.pastKnown)
                }
            }
        }
        Repeater {
            model: page.past.slice(0, page.pastRows)
            delegate: SetRow {
                id: was
                required property var modelData
                // a program that has an icon on this computer is shown by it; a library or a tool without one by the box
                readonly property bool known: LookIcons.path(String(was.modelData.name || "")) !== ""
                lead: [
                    SetDisc { visible: !was.known; want: "box"; glyph: "box"; size: 32 },
                    SetHero.Mark { visible: was.known; anchors.centerIn: parent; size: 28; glow: 0.16; icon: was.known ? String(was.modelData.name) : ""; name: String(was.modelData.name || ""); Accessible.ignored: true }
                ]
                title: String(was.modelData.name || "") + (was.modelData.to ? "  " + was.modelData.to : "")
                sub: was.modelData.source === "flatpak" ? qsTr("Flatpak") : qsTr("System package")
                valueText: page.whenOf(Number(was.modelData.ts))
            }
        }
    }
}
