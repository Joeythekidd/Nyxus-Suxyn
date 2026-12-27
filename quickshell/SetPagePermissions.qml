pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & security ▸ App permissions (sec-privacy-perms, Q-032, 2026-12-04).
//
// macOS's Privacy & Security ▸ Microphone / Camera / Screen Recording, and Windows' "Let apps
// access your microphone": every app that has used the microphone, the camera or the screen
// is listed under it with a switch. Off = that app is denied:
//   microphone  it keeps running and hears SILENCE (its recording is muted inside PipeWire the
//               moment it starts, and muted again if it unmutes itself);
//   camera, screen  its link to the camera / the screen share is cut: it gets no picture.
// The enforcement is nyxus-permguard (a user service, event-driven on PipeWire); this page only
// reads `nyxus-permguard status --json` and writes the choices with `nyxus-permguard deny|allow`
// (they live in ~/.config/nyxus/app-permissions.json, NOT settings.json). No password anywhere.
// An app can be denied BEFORE it ever asks (its program name), as Windows allows.
// Honest limits, said on the page: an app that opens the camera device directly (not through
// PipeWire) is not stopped (the privacy pill still shows it); location and files have a gate
// only for sandboxed (Flatpak) apps, set here through `nyxus-permguard flatpak-set`.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("App permissions")
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    property var st: ({})
    property bool read: false
    property string error: ""
    // T-0243: each of these is a part of the answer that can be missing while the rest is there. The guard's tool says
    // nothing about two of them (a PipeWire that is down reads as "no streams", a broken history as "nobody was seen"),
    // so the page asks for them itself.
    readonly property bool known: page.read && page.error === ""       // the tool answered: choices, the guard, who was seen
    property bool liveKnown: false        // PipeWire answered: "no app is listening" may be said
    property bool choicesBad: false       // the file of choices is there and cannot be read: the guard denies nobody
    property bool boxesKnown: false       // Flatpak answered (or is not installed): "no sandboxed apps" may be said
    property string busyKey: ""          // "<kind>|<app>" while its switch is being written
    property string note: ""
    property string addKind: "mic"

    readonly property var kinds: [
        { k: "mic", title: qsTr("Microphone"), icon: "mic",
          off: qsTr("Hears silence"), what: qsTr("used the microphone") },
        { k: "camera", title: qsTr("Camera"), icon: "cam",
          off: qsTr("Gets no picture"), what: qsTr("used the camera") },
        { k: "screen", title: qsTr("Screen sharing"), icon: "display",
          off: qsTr("Gets no picture"), what: qsTr("shared the screen") }
    ]

    function load() { if (!statusProc.running) statusProc.running = true; pastFile.reload(); }
    property bool asked: false          // Working/Done on the button only for a check the owner asked for
    Component.onCompleted: page.load()
    onReshown: { page.nowMs = Date.now(); page.load(); }

    Process {
        id: statusProc
        command: ["env", page.execPath, "sh", "-c",
          'command -v nyxus-permguard >/dev/null 2>&1 || { echo __NOTOOL__; exit 0; }; nyxus-permguard status --json || exit 1; '
          + 'timeout 6 "${NYXUS_PERMGUARD_PWDUMP:-pw-dump}" --no-colors >/dev/null || echo __NOLIVE__; '
          + 'if command -v flatpak >/dev/null; then timeout 10 flatpak list --app --columns=application >/dev/null || echo __NOBOXES__; fi']
        stdout: StdioCollector { id: statusOut }
        stderr: StdioCollector { id: statusErr }
        // judged when the tool is gone, by what it wrote AND how it ended; a read that fails takes the last answer with
        // it, so that no switch stands in a position nobody could confirm
        onExited: function (code) {
            var t = String(statusOut.text || ""), d = null;
            if (t.indexOf("__NOTOOL__") < 0 && code === 0) {
                try { d = JSON.parse(t.replace(/\n?__NO[A-Z]+__/g, "")); } catch (e) { d = null; }
                if (d !== null && (typeof d !== "object" || !d.config)) d = null;
            }
            page.st = d || ({});
            page.error = d ? "" : t.indexOf("__NOTOOL__") >= 0 ? qsTr("App permissions (nyxus-permguard) are not installed") : qsTr("App permissions gave no answer");
            page.liveKnown = d !== null && t.indexOf("__NOLIVE__") < 0 && !d.stream_error;
            page.boxesKnown = d !== null && t.indexOf("__NOBOXES__") < 0;
            page.choicesBad = d !== null && /cannot read .*app-permissions/.test(String(statusErr.text || ""));
            page.read = true;
        }
    }

    // ── what the guard wrote down (T-0243) ───────────────────────────────────────────────────────────────────
    // Its own record: who used what, since when, how often, and the last 200 things it did. The tool hands out 50 of
    // those and says nothing when the file cannot be read, so the page reads the file.   "" | ok | none | bad
    property string pastState: ""
    property var past: ({ seen: {}, events: [] })
    readonly property bool pastKnown: page.pastState === "ok" || page.pastState === "none"
    FileView {
        id: pastFile
        path: Quickshell.env("NYXUS_PERMGUARD_STATE") || ((Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/nyxus/permguard.json")
        printErrors: false
        onLoaded: {
            var d = null;
            try { d = JSON.parse(String(pastFile.text())); } catch (e) { d = null; }
            // a record of another shape, or with holes in it, is one that cannot be read: "Nothing blocked yet" and every count
            // would be said of what is missing
            var good = page.plain(d) && (d.seen === undefined || page.plain(d.seen)) && (d.events === undefined || Array.isArray(d.events) && d.events.every(page.plain));
            for (var k in good && d.seen || {}) good = good && page.plain(d.seen[k]) && Object.keys(d.seen[k]).every(function (a) { return page.plain(d.seen[k][a]); });
            page.past = good ? { seen: d.seen || {}, events: d.events || [] } : { seen: {}, events: [] };
            page.pastState = good ? "ok" : "bad";
        }
        onLoadFailed: function (error) { page.past = { seen: {}, events: [] }; page.pastState = error === FileViewError.FileNotFound ? "none" : "bad"; }
    }
    function plain(o) { return o !== null && typeof o === "object" && !Array.isArray(o); }
    readonly property int daySpan: 14
    function dayOf(t) { var d = new Date(t * 1000); return Math.round(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000); }
    // the moment the page speaks from (T-0243): "Yesterday", "3 h ago" and the fourteen days are said against it, never against
    // the moment they were written. It moves on with each minute, so the first one of a new day too, and when the page is shown again.
    property real nowMs: Date.now()
    readonly property int dayNow: page.dayOf(page.nowMs / 1000)
    SystemClock { id: minute; precision: SystemClock.Minutes; onDateChanged: page.nowMs = Math.max(Date.now(), minute.date.getTime()) }
    function dateOf(day) { var d = new Date(day * 86400000); return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()); }     // dayOf, the other way round
    function stopped(e) { return e.what === "muted" || e.what === "muted-again" || e.what === "blocked"; }
    // the first moment the record speaks of; NaN when it holds nothing
    readonly property real pastSince: {
        var m = Infinity, seen = page.past.seen;
        for (var k in seen) for (var a in seen[k]) if (Number(seen[k][a].first) > 0) m = Math.min(m, Number(seen[k][a].first));
        page.past.events.forEach(function (e) { if (Number(e.t) > 0) m = Math.min(m, Number(e.t)); });
        // a full list has let its oldest entries go: before its first one nothing is known
        if (page.past.events.length >= 200) m = Number(page.past.events[0].t);
        return isFinite(m) ? m : NaN;
    }
    // fourteen days, oldest first: how often an app was stopped; `known` false before the record begins
    readonly property var stopDays: {
        var today = page.dayNow, out = [], from = isNaN(page.pastSince) ? today + 1 : page.dayOf(page.pastSince);
        for (var i = page.daySpan - 1; i >= 0; --i) {
            var at = page.dateOf(today - i);
            out.push({ n: 0, dom: at.getDate(), known: today - i >= from });
        }
        page.past.events.forEach(function (e) {
            var back = today - page.dayOf(Number(e.t) || 0);
            if (page.stopped(e) && back >= 0 && back < page.daySpan) out[page.daySpan - 1 - back].n++;
        });
        return out;
    }
    function many(n) { return Number(n).toLocaleString(Qt.locale(), "f", 0); }
    readonly property int stopCount: page.stopDays.reduce(function (n, d) { return n + d.n; }, 0)
    readonly property int stopKnown: page.stopDays.filter(function (d) { return d.known; }).length
    readonly property int pastRows: Math.max(6, Math.min(24, Math.floor((page.height - 1552) / 56)))

    Process {
        id: setProc
        property string want: ""
        stdout: StdioCollector { id: setOut }
        stderr: StdioCollector { id: setErr }
        onExited: function (code) {
            page.note = code === 0 ? (page.known && page.st.running !== true ? qsTr("Saved. Nothing enforces it until the permission guard runs.") : setProc.want || String(setOut.text || "").trim())
                                   : qsTr("Not changed: %1").arg(String(setErr.text || "").trim() || qsTr("the tool gave no reason"));
            page.busyKey = "";
            page.load();
        }
    }
    function setAllowed(kind, app, allowed) {
        if (setProc.running) return;
        page.busyKey = kind + "|" + app;
        // what the row will say once it worked, in words (the tool's own line is for a terminal)
        var what = ({ mic: qsTr("the microphone"), camera: qsTr("the camera"), screen: qsTr("screen sharing") })[kind] || kind;
        setProc.want = allowed ? qsTr("%1 may use %2 again").arg(app).arg(what)
                     : (kind === "mic" ? qsTr("%1 is switched off from %2 · it hears silence from now on").arg(app).arg(what)
                        : qsTr("%1 is switched off from %2 · it gets no picture from now on").arg(app).arg(what));
        setProc.command = ["env", page.execPath, "nyxus-permguard", allowed ? "allow" : "deny", kind, app];
        setProc.running = true;
    }
    function setFlatpak(gate, app, yes) {
        if (setProc.running) return;
        page.busyKey = gate + "|" + app;
        setProc.want = "";
        setProc.command = ["env", page.execPath, "nyxus-permguard", "flatpak-set", gate, app, yes ? "yes" : "no"];
        setProc.running = true;
    }

    // one list per kind: every app seen using it, every app denied (even if never seen), sorted;
    // a row = { app, denied, last, count, now }
    function denyList(kind) { return ((page.st.config || {})[kind] || {}).deny || []; }
    function isDenied(kind, app) {
        var d = page.denyList(kind), a = String(app).toLowerCase();
        for (var i = 0; i < d.length; ++i) if (String(d[i]).toLowerCase() === a) return true;
        return false;
    }
    function rowsFor(kind) {
        // the tool hands out the record as the file has it, holes and all
        var seen = page.plain(page.st.seen) && page.plain(page.st.seen[kind]) ? page.st.seen[kind] : {}, src = {};
        for (var one in seen) if (page.plain(seen[one])) src[one] = seen[one];
        var rows = {}, now = page.st.streams || [];
        for (var app in src) {
            var r = src[app];
            var ids = r.ids || [];
            var den = page.isDenied(kind, app);
            for (var j = 0; j < ids.length && !den; ++j) den = page.isDenied(kind, ids[j]);
            rows[app.toLowerCase()] = { app: app, denied: den, last: r.last || 0, first: r.first || 0, count: r.count || 0, now: false,
                                        bin: ids.length ? String(ids[0]) : app };
        }
        var d = page.denyList(kind);
        for (var i = 0; i < d.length; ++i) {
            var key = String(d[i]).toLowerCase(), hit = false;
            for (var k in rows) {
                var ids2 = (src[rows[k].app] || {}).ids || [];
                for (var m = 0; m < ids2.length; ++m) if (String(ids2[m]).toLowerCase() === key) hit = true;
            }
            if (!hit && !rows[key]) rows[key] = { app: d[i], denied: true, last: 0, count: 0, now: false, bin: d[i] };
        }
        for (var n = 0; n < now.length; ++n) {
            if (now[n].kind !== kind) continue;
            var nk = String(now[n].app).toLowerCase();
            if (rows[nk]) rows[nk].now = true;
            else rows[nk] = { app: now[n].app, denied: now[n].denied, last: 0, count: 0, now: true, bin: now[n].app };
        }
        var out = [];
        for (var z in rows) out.push(rows[z]);
        out.sort(function (a, b) { return a.now !== b.now ? (a.now ? -1 : 1) : String(a.app).localeCompare(String(b.app)); });
        return out;
    }
    function ago(t) {
        if (!t) return "";
        var s = Math.max(0, Math.floor(page.nowMs / 1000) - t);
        if (s < 60) return qsTr("just now");
        if (s < 3600) return qsTr("%1 min ago").arg(Math.floor(s / 60));
        if (s < 86400) return qsTr("%1 h ago").arg(Math.floor(s / 3600));
        return s < 172800 ? qsTr("1 day ago") : qsTr("%1 days ago").arg(Math.floor(s / 86400));
    }
    function iconFor(app) {
        var de = DesktopEntries.heuristicLookup(String(app));
        return de ? String(de.icon || "") : "";
    }
    function eventLine(e) {
        var what = { "muted": qsTr("microphone muted"), "muted-again": qsTr("unmuted itself, muted again"),
                     "unmuted": qsTr("microphone given back"), "blocked": qsTr("picture blocked"),
                     "choices": qsTr("choices changed"), "cleared": qsTr("microphone settled") }[e.what] || e.what;
        return e.app ? e.app + " · " + what : what;
    }
    function whenOf(s) {                    // an hour alone would pass for today's
        if (!(s > 0)) return "";
        var back = page.dayNow - page.dayOf(s), d = new Date(s * 1000), t = Qt.formatTime(d, Prefs.timeFmt);
        return back === 0 ? t : back === 1 ? qsTr("Yesterday") + " " + t : Qt.formatDate(d, "MMM d") + ", " + t;
    }

    // ── the guard itself ───────────────────────────────────────────────
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property var all: { page.st; return page.kinds.map(function (k) { var r = page.rowsFor(k.k); return { k: k, n: r.length, now: r.filter(function (x) { return x.now && !x.denied; }).length, off: r.filter(function (x) { return x.denied; }).length }; }); }
            readonly property int live: all.reduce(function (n, x) { return n + x.now; }, 0)
            readonly property int off: all.reduce(function (n, x) { return n + x.off; }, 0)
            readonly property bool good: page.known && page.st.running === true && !page.choicesBad
            art: "eye"; artState: ({ on: live > 0 })
            title: !page.read ? qsTr("Reading who may see and hear you") : page.error !== "" ? qsTr("Permissions cannot be read") : live > 0 ? (live === 1 ? qsTr("1 app is using a device") : qsTr("%1 apps are using a device").arg(live)) : !page.liveKnown ? qsTr("Who is using a device now is not known") : qsTr("No app is watching or listening")
            status: !page.read ? qsTr("Reading") : page.error !== "" ? qsTr("No answer") : good ? qsTr("Enforced") : qsTr("Not enforced")
            statusTone: !page.read || page.error !== "" ? "dim" : good ? "ok" : "hot"
            sub: !page.read ? "" : page.error !== "" ? page.error : page.choicesBad ? qsTr("The file with your choices cannot be read, so nothing is switched off until it is mended") : good ? qsTr("An app you switch off below hears silence or gets no picture, from the moment it starts") : qsTr("Your choices are saved, but nothing enforces them until the guard runs")
            reads: !page.known ? [] : all.map(function (x) {
                var sure = page.pastKnown || x.n > 0;       // no record to read: a number of apps would be made up
                return { label: x.k.title, value: sure ? String(x.n) : "", unit: !sure ? "" : x.n === 1 ? qsTr("app") : qsTr("apps"), pips: Math.min(8, x.n), pipsOn: Math.max(0, Math.min(8, x.n) - x.off), corner: x.now > 0 ? qsTr("In use") : "",
                    note: x.now > 0 ? qsTr("%1 using it now").arg(x.now) : !sure ? qsTr("not known") : x.n === 0 ? qsTr("nobody has asked yet") : x.off > 0 ? qsTr("%1 switched off").arg(x.off) : qsTr("all allowed") }; })
            note: page.note
            SetButton { text: qsTr("Check again"); icon: "refresh"; busy: statusProc.running && page.asked; onClicked: { page.asked = true; page.load(); } }
            SetButton { text: qsTr("Privacy"); icon: "shield"; onClicked: Bus.openSettings("privacy") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            tone: page.tone
            SetRow {
                icon: "shield"
                title: !page.read ? qsTr("Reading…")
                       : page.error !== "" ? page.error
                       : page.st.running ? qsTr("App permissions are enforced")
                       : qsTr("The permission guard is not running")
                sub: !page.read || page.error !== "" ? ""
                     : page.st.running ? qsTr("Apps you switch off below hear silence or get no picture, from the moment they start")
                     : qsTr("Your choices are saved but nothing enforces them until it runs: it starts at sign-in (nyxus-permguard.service)")
                chip: !page.read || page.error !== "" ? "" : (page.st.running ? qsTr("On") : qsTr("Off"))
                chipTone: page.st.running ? "ok" : "warn"
                SetButton {
                    small: true; ghost: true; icon: "refresh"
                    text: qsTr("Check again")
                    busy: statusProc.running && page.asked
                    onClicked: { page.asked = true; page.load(); }
                }
            }
            SetRow {
                visible: page.note !== ""
                icon: "info"
                title: page.note
            }
        } }

    // ── how often an app was stopped (T-0243): the guard's own record, a bar a day ─────────────────────────
    SetCard {
        visible: page.pastState === "ok" && page.stopKnown > 0
        heading: qsTr("Stopped by the guard")
        tone: page.tone
        summary: page.stopKnown === 1 ? qsTr("today") : qsTr("last %1 days").arg(page.stopKnown)
        Item {
            Layout.fillWidth: true
            implicitHeight: stopRow.implicitHeight + 2 * Theme.s6
            RowLayout {
                id: stopRow
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s6 }
                spacing: Theme.s8
                SetHero.Figure {
                    Layout.alignment: Qt.AlignVCenter
                    px: Theme.typePx(40)
                    value: page.many(page.stopCount)
                    unit: page.stopCount === 1 ? qsTr("time") : qsTr("times")
                    caption: qsTr("silenced or blocked")
                }
                Days {
                    Layout.fillWidth: true
                    list: page.stopDays
                    Accessible.name: qsTr("Apps were stopped %1 times in the last %2 days").arg(page.many(page.stopCount)).arg(page.stopKnown)
                }
            }
        }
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
                    height: Math.round(Theme.s4 + (days.tall - Theme.s4 - Theme.s2) * day.modelData.n / days.most)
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

    // ── one card per kind ──────────────────────────────────────────────
    Repeater {
        model: page.kinds
        delegate: SetCard {
            id: kc
            required property var modelData
            readonly property var appRows: page.rowsFor(kc.modelData.k)
            readonly property bool sure: page.known && page.pastKnown
            heading: kc.modelData.title
            tone: page.tone
            SetRow {
                visible: kc.appRows.length === 0
                icon: kc.modelData.icon
                title: !page.read || page.pastState === "" ? qsTr("Reading…") : !kc.sure ? qsTr("Which apps have %1 is not known").arg(kc.modelData.what) : qsTr("No app has %1 yet").arg(kc.modelData.what)
                sub: !page.read || page.pastState === "" ? "" : !page.known ? qsTr("The permission tool gave no answer") : !kc.sure ? qsTr("The record of who used it cannot be read") : qsTr("Apps appear here the first time they ask; you can also switch one off before that, below")
            }
            Repeater {
                model: kc.appRows
                delegate: SetRow {
                    id: ar
                    required property var modelData
                    readonly property bool stopped: ar.modelData.denied && page.st.running === true      // a choice nobody enforces stops nothing
                    lead: SetAppIcon { icon: page.iconFor(ar.modelData.bin); name: String(ar.modelData.app); size: 32 }
                    title: String(ar.modelData.app)
                    sub: {
                        var bits = [];
                        if (ar.modelData.now) bits.push(ar.stopped ? qsTr("Asking now · denied") : qsTr("Using it now"));
                        else if (ar.modelData.last) bits.push(qsTr("Last %1").arg(page.ago(ar.modelData.last)));
                        if (ar.modelData.count > 1 && ar.modelData.first)
                            bits.push(qsTr("%1 times since %2").arg(page.many(ar.modelData.count)).arg(Qt.formatDate(new Date(ar.modelData.first * 1000), "MMM d")));
                        else if (page.pastKnown && !ar.modelData.now && !ar.modelData.last) bits.push(qsTr("Switched off before it asked"));
                        if (ar.modelData.denied) bits.push(ar.stopped ? kc.modelData.off : qsTr("Switched off, but nothing enforces it now"));
                        return bits.join(" · ");
                    }
                    chip: ar.modelData.now ? (ar.stopped ? qsTr("Blocked") : qsTr("In use")) : ""
                    chipTone: ar.modelData.denied ? "warn" : "ok"
                    SetSwitch {
                        checked: !ar.modelData.denied
                        pending: page.busyKey === kc.modelData.k + "|" + ar.modelData.bin
                        tone: page.tone
                        Accessible.name: qsTr("%1 may use the %2").arg(ar.modelData.app).arg(kc.modelData.title)
                        onToggled: function (v) { page.setAllowed(kc.modelData.k, String(ar.modelData.bin), v); }
                    }
                }
            }
        }
    }

    // ── switch one off before it asks ──────────────────────────────────
    SetCard {
        heading: qsTr("Switch off an app before it asks")
        tone: page.tone
        SetRow {
            icon: "minus"
            title: qsTr("What to switch off")
            sub: qsTr("The microphone, the camera or screen sharing")
            SetChoice {
                id: addChoice
                tone: page.tone
                readonly property var labels: [qsTr("Microphone"), qsTr("Camera"), qsTr("Screen")]
                options: addChoice.labels
                value: addChoice.labels[["mic", "camera", "screen"].indexOf(page.addKind)]
                onChosen: function (v) { page.addKind = ["mic", "camera", "screen"][Math.max(0, addChoice.labels.indexOf(v))]; }
            }
        }
        SetRow {
            icon: "apps"
            title: qsTr("Program name")
            sub: qsTr("As it runs: discord, zoom, firefox (any case)")
            RowLayout {
                spacing: Theme.s3
                SetField {
                    id: addField
                    Layout.preferredWidth: 180
                    placeholder: qsTr("program name")
                    invalid: addField.text.trim().length > 0 && !/^[A-Za-z0-9._ -]+$/.test(addField.text.trim())
                    onAccepted: addBtn.clicked()
                }
                SetButton {
                    id: addBtn
                    small: true
                    text: qsTr("Switch off")
                    enabled: page.known && addField.text.trim().length > 0 && !addField.invalid && !setProc.running
                    onClicked: {
                        page.setAllowed(page.addKind, addField.text.trim(), false);
                        addField.text = "";
                    }
                }
            }
        }
    }

    // ── sandboxed apps: location and files ─────────────────────────────
    SetCard {
        heading: qsTr("Location and files")
        tone: page.tone
        SetRow {
            visible: (page.st.flatpak || []).length === 0
            icon: "lock"
            title: !page.read ? qsTr("Reading…") : !page.boxesKnown ? qsTr("Which sandboxed (Flatpak) apps are installed is not known") : qsTr("No sandboxed (Flatpak) apps are installed")
            sub: qsTr("Only sandboxed apps can be kept from your location and your files; other apps run with your own rights.")
        }
        Repeater {
            model: page.st.flatpak || []
            delegate: SetRow {
                id: fr
                required property var modelData
                lead: SetAppIcon { icon: String(fr.modelData); name: String(fr.modelData); size: 32 }
                title: String(fr.modelData)
                sub: qsTr("Location · Home folder")
                RowLayout {
                    spacing: Theme.s3
                    SetButton {
                        small: true; ghost: true; text: qsTr("No location")
                        busy: page.busyKey === "location|" + fr.modelData
                        onClicked: page.setFlatpak("location", String(fr.modelData), false)
                    }
                    SetButton {
                        small: true; ghost: true; text: qsTr("No home folder")
                        busy: page.busyKey === "files|" + fr.modelData
                        onClicked: page.setFlatpak("files", String(fr.modelData), false)
                    }
                }
            }
        }
        SetRow {
            icon: "info"
            title: qsTr("Stored permissions and Reset are in Privacy")
            navigates: true
            onActivated: Bus.openSettings("privacy")
        }
    }

    // ── what the guard has done ────────────────────────────────────────
    SetCard {
        heading: qsTr("Recent activity")
        tone: page.tone
        SetRow {
            visible: page.past.events.length === 0
            icon: "clock"
            title: page.pastState === "" ? qsTr("Reading…") : page.pastState === "bad" ? qsTr("What was blocked is not known") : qsTr("Nothing blocked yet")
            sub: page.pastState === "bad" ? qsTr("The permission guard's own record cannot be read") : ""
            Loader {
                active: page.pastState === "bad"; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; onClicked: page.load() }
            }
        }
        Repeater {
            model: page.past.events.slice(-page.pastRows).reverse()
            delegate: SetRow {
                id: er
                required property var modelData
                icon: er.modelData.kind === "mic" ? "mic" : er.modelData.kind === "camera" ? "cam"
                      : er.modelData.kind === "screen" ? "display" : "gear"
                title: page.eventLine(er.modelData)
                valueText: page.whenOf(er.modelData.t)
                sub: String(er.modelData.detail || "")
            }
        }
        SetRow {
            icon: "warn"
            title: qsTr("What this cannot stop")
            sub: qsTr("An app that opens the camera device itself, not through PipeWire, still gets a picture; the privacy pill at the top right shows it the moment it does. A program that records the screen without asking through the share picker is not seen.")
        }
    }
}
