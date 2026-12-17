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

    function load() { statusProc.running = true; }
    property bool asked: false          // Working/Done on the button only for a check the owner asked for
    Component.onCompleted: page.load()
    onReshown: page.load()

    Process {
        id: statusProc
        command: ["env", page.execPath, "sh", "-c",
          'command -v nyxus-permguard >/dev/null 2>&1 || { echo __NOTOOL__; exit 0; }; nyxus-permguard status --json']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(text || "");
                page.read = true;
                if (t.indexOf("__NOTOOL__") >= 0) { page.error = qsTr("App permissions (nyxus-permguard) are not installed"); return; }
                try { page.st = JSON.parse(t); page.error = ""; }
                catch (e) { page.error = qsTr("App permissions gave no answer"); }
            }
        }
    }
    Process {
        id: setProc
        property string want: ""
        stdout: StdioCollector { id: setOut }
        stderr: StdioCollector { id: setErr }
        onExited: function (code) {
            page.note = code === 0 ? (setProc.want || String(setOut.text || "").trim())
                                   : qsTr("Not changed: %1").arg(String(setErr.text || "").trim());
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
        var seen = (page.st.seen || {});
        var src = kind === "mic" ? (seen.mic || {}) : (seen[kind] || {});
        var rows = {}, now = page.st.streams || [];
        for (var app in src) {
            var r = src[app];
            var ids = r.ids || [];
            var den = page.isDenied(kind, app);
            for (var j = 0; j < ids.length && !den; ++j) den = page.isDenied(kind, ids[j]);
            rows[app.toLowerCase()] = { app: app, denied: den, last: r.last || 0, count: r.count || 0, now: false,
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
        var s = Math.max(0, Math.floor(Date.now() / 1000) - t);
        if (s < 60) return qsTr("just now");
        if (s < 3600) return qsTr("%1 min ago").arg(Math.floor(s / 60));
        if (s < 86400) return qsTr("%1 h ago").arg(Math.floor(s / 3600));
        return qsTr("%1 days ago").arg(Math.floor(s / 86400));
    }
    function iconFor(app) {
        var de = DesktopEntries.heuristicLookup(String(app));
        return de ? String(de.icon || "") : "";
    }
    function eventLine(e) {
        var what = { "muted": qsTr("microphone muted"), "muted-again": qsTr("unmuted itself, muted again"),
                     "unmuted": qsTr("microphone given back"), "blocked": qsTr("picture blocked"),
                     "choices": qsTr("choices changed") }[e.what] || e.what;
        var when = new Date(e.t * 1000);
        return Qt.formatTime(when, Prefs.timeFmt) + " · " + (e.app ? e.app + " · " : "") + what;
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
            readonly property bool good: page.read && page.error === "" && page.st.running === true
            art: "eye"; artState: ({ on: live > 0 })
            title: !page.read ? qsTr("Reading who may see and hear you") : page.error !== "" ? qsTr("Permissions cannot be read") : live > 0 ? (live === 1 ? qsTr("1 app is using a device") : qsTr("%1 apps are using a device").arg(live)) : qsTr("No app is watching or listening")
            status: !page.read ? qsTr("Reading") : page.error !== "" ? qsTr("Not installed") : good ? qsTr("Enforced") : qsTr("Not enforced")
            statusTone: !page.read || page.error !== "" ? "dim" : good ? "ok" : "hot"
            sub: !page.read ? "" : page.error !== "" ? page.error : good ? qsTr("An app you switch off below hears silence or gets no picture, from the moment it starts") : qsTr("Your choices are saved, but nothing enforces them until the guard runs")
            reads: page.error !== "" ? [] : all.map(function (x) { return { label: x.k.title, value: String(x.n), unit: x.n === 1 ? qsTr("app") : qsTr("apps"), pips: Math.min(8, x.n), pipsOn: Math.max(0, x.n - x.off), hot: x.now > 0, hotText: qsTr("LIVE"),
                note: !page.read ? qsTr("Reading…") : x.now > 0 ? qsTr("%1 using it now").arg(x.now) : x.n === 0 ? qsTr("nobody has asked yet") : x.off > 0 ? qsTr("%1 switched off").arg(x.off) : qsTr("all allowed") }; })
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

    // ── one card per kind ──────────────────────────────────────────────
    Repeater {
        model: page.kinds
        delegate: SetCard {
            id: kc
            required property var modelData
            readonly property var appRows: page.rowsFor(kc.modelData.k)
            heading: kc.modelData.title
            tone: page.tone
            SetRow {
                visible: kc.appRows.length === 0
                icon: kc.modelData.icon
                title: qsTr("No app has %1 yet").arg(kc.modelData.what)
                sub: qsTr("Apps appear here the first time they ask; you can also switch one off before that, below")
            }
            Repeater {
                model: kc.appRows
                delegate: SetRow {
                    id: ar
                    required property var modelData
                    lead: SetAppIcon { icon: page.iconFor(ar.modelData.bin); name: String(ar.modelData.app); size: 32 }
                    title: String(ar.modelData.app)
                    sub: {
                        var bits = [];
                        if (ar.modelData.now) bits.push(ar.modelData.denied ? qsTr("Asking now · denied") : qsTr("Using it now"));
                        else if (ar.modelData.last) bits.push(qsTr("Last %1").arg(page.ago(ar.modelData.last)));
                        else bits.push(qsTr("Switched off before it asked"));
                        if (ar.modelData.denied) bits.push(kc.modelData.off);
                        return bits.join(" · ");
                    }
                    chip: ar.modelData.now ? (ar.modelData.denied ? qsTr("Blocked") : qsTr("In use")) : ""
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
                    enabled: addField.text.trim().length > 0 && !addField.invalid && !setProc.running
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
            title: qsTr("No sandboxed (Flatpak) apps are installed")
            sub: qsTr("Only sandboxed apps can be kept from your location and your files; other apps run with your own rights. Location services off (Privacy) stops every app.")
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
            visible: (page.st.events || []).length === 0
            icon: "clock"
            title: qsTr("Nothing blocked yet")
        }
        Repeater {
            model: (page.st.events || []).slice(-8).reverse()
            delegate: SetRow {
                id: er
                required property var modelData
                icon: er.modelData.kind === "mic" ? "mic" : er.modelData.kind === "camera" ? "cam"
                      : er.modelData.kind === "screen" ? "display" : "gear"
                title: page.eventLine(er.modelData)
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
