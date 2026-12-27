pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Display.   MODULE 1.
//
// ── the backend ─────────────────────────────────────────────────────────
//   `hyprctl monitors -j`     what is connected, at what mode, and every mode
//                             the panel reports it can do
//   `hyprctl keyword monitor` set resolution, refresh, position, scale
//   `nyxus-brightness`        backlight, on machines that have one. The
//                             helper is the ONE writer (TRK-980): it picks
//                             the backlight-class device with the largest
//                             max_brightness, clamps to a floor, logs the
//                             device to stderr and exits non-zero with a
//                             message when there is no backlight — which
//                             this page shows in the row instead of a
//                             slider that silently writes nowhere. The 08-20
//                             Alienware boot drove the panel DARK at 100%
//                             through a bare `brightnessctl set N%` whose
//                             device was whatever sysfs listed first.
//   `wlsunset`                colour temperature — the ONE night-light
//                             backend this image packages (packages.x86_64
//                             line 735). Until 2026-08-15 this page called
//                             `hyprsunset` and `gammastep`; NEITHER is
//                             packaged and neither is in the official repos,
//                             so the switch could never do anything on a
//                             shipped image (GAP-936). The GTK Display page
//                             had wlsunset right all along, which is why
//                             nothing here ever looked broken in review.
//
// The modes offered are **the ones the display actually reports**, never a
// hard-coded list. A settings page that offers 1920×1080 to a panel that
// cannot do it produces a black screen and a person who cannot get back.
//
// ── the safety rule this page follows ───────────────────────────────────
// A mode change can leave you unable to see the window that made it. So a mode
// is applied and then **confirmed**: if you do not press Keep within fifteen
// seconds, the previous mode is put back. That is what every desktop does, and
// it is the difference between a resolution picker and a trap.
//
// B5 (T-0097): the way back does not live on this page. Esc, another page or a
// closed Settings window takes the page and its countdown away, and the mode
// nobody can read used to stay. So before anything changes, a process of its
// own is started that puts the last confirmed layout back when the time is up,
// unless Keep (or Undo) came first. No such process, no change. Leaving the
// page while it asks counts as Undo.
//
// ── the shader dials ────────────────────────────────────────────────────
// TRK-3121 — living wallpaper and Voyage are OUR settings, not Hyprland's.
// `shell.qml` reads `livewall_*` / `voyage_*` from the store. They used to
// write JSON only; the comment here claiming Prefs/Starlight3D already
// read them was false. They live on this page because they look like
// display settings.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    title: qsTr("Display")
    blurb: qsTr("Resolution, refresh rate, brightness and Night light.")

    // A command that fails says so in ONE banner at the top of the page, in the row family
    // (SetPage's own failure note is loose amber text above the first section; batch 1 retires it
    // on this page). The note clears itself when the same command next succeeds.
    property var problems: []
    function problem(code, msg) {
        if (code !== 0) {
            if (page.problems.indexOf(msg) < 0)
                page.problems = page.problems.concat([msg]);
        } else {
            page.problems = page.problems.filter(function (x) { return x !== msg; });
        }
    }
    SetBanner {
        visible: page.problems.length > 0
        text: page.problems.join(" · ")
    }

    property var monitors: []
    property bool probed: false
    property string lastError: ""
    property var arrangeDraft: ({})
    // AppSlot: a staged layout, mirror or colour profile not applied yet keeps Settings built
    // (and so does a change still waiting for Keep: B5)
    readonly property bool slotDirty: page.arrangementDirty() || page.mirrorDirty() || page.iccDirty()
                                      || page.pendingMonitor !== ""
    property var arrangeFrame: ({ minX: 0, minY: 0, w: 1, h: 1 })
    property string arrangePicked: ""
    property string mirrorPicked: ""
    property string mirrorDraftSource: ""
    property bool iccAvailable: false
    property string iccReason: ""
    property var iccProfiles: []

    // ── mode confirmation ───────────────────────────────────────────────
    property string pendingMonitor: ""
    property var previousSpecs: []          // the last CONFIRMED layout, one `monitor` rule per screen
    property int countdown: 0
    readonly property int confirmSecs: 15
    // The file that says "this change is not confirmed yet" (B5). Whoever removes it decides: Keep, Undo and the
    // guard process all take it with `rm`, which works for exactly one of them.
    property string ticket: ""
    property bool undoWanted: false         // Undo was asked for while the change was still being made

    // TRK-3426: skyMode/voyageOn/voyageLive/starlightOverlayLive moved to
    // SetPageBackground with the cards that read them — nothing left on
    // this page gates on the sky.

    // Two probes on open, both one-shot: what monitors exist, and whether
    // `wlsunset` is really on this machine. The second decides whether the
    // night-light switch can be offered at all, so it has to answer before
    // that card can tell the truth about itself.
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.probe();
        probeSunset.running = true;
        probeBacklight.running = true;
        probeIcc.running = true;
    }

    Component.onCompleted: {
        page.probe();
        probeSunset.running = true;
        probeBacklight.running = true;
        probeIcc.running = true;
        probeIccProfiles.running = true;
    }

    function probe() { if (!mon.running) mon.running = true; else page.probeAgain = true; }
    property bool probeAgain: false

    // Q-010: a screen plugged in or pulled while this page is open. The list, the pickers and the
    // arrangement canvas are re-read at once (they were only read when the page opened).
    Connections {
        target: Quickshell
        function onScreensChanged() { page.probe(); }
    }
    // ... and again once the new-screen scale rule has run (decision 37), which changes a screen's
    // scale without adding or removing one
    Connections {
        target: WinCtl
        function onScreensSettled() { page.probe(); }
    }

    Process {
        id: mon
        running: false
        // `monitors all`, not `monitors`: the plain list leaves out a screen that is showing a copy of
        // another, so the moment a mirror was applied that screen vanished from this page and nothing here
        // could un-mirror it (Q-010). `all` also lists screens that are switched off; those are dropped below.
        command: ["hyprctl", "-j", "monitors", "all"]
        stdout: StdioCollector {
            onStreamFinished: {
                var d;
                try {
                    d = JSON.parse(String(this.text));
                } catch (e) {
                    page.lastError = "hyprctl did not return JSON: " + e;
                    page.probed = true;
                    return;
                }
                page.monitors = (Array.isArray(d) ? d : []).filter(function (m) { return m && !m.disabled; });
                page.resetArrangement();
                page.resetMirrorDraft();
                page.probed = true;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Display: " + m);
            }
        }
        onExited: function (code) {
            page.problem(code, qsTr("Could not read the list of screens."));
            if (page.probeAgain) { page.probeAgain = false; page.probe(); }   // a change arrived mid-read
        }
    }

    Process {
        id: actor
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") {
                    page.lastError = m;
                    console.warn("Display: " + m);
                }
            }
        }
        onRunningChanged: if (!actor.running) { page.probe(); if (page.undoWanted) page.undo(); }
        onExited: function (code) { page.problem(code, qsTr("The screen change was not accepted.")); }
    }

    // Hyprland's monitor keyword takes one string:
    //   NAME,WIDTHxHEIGHT@HZ,POSITION,SCALE[,transform,N]
    // Position and scale are carried through from what the monitor is already
    // doing, because this page changes one thing at a time and re-stating the
    // others from stale values is how a second display ends up on top of the
    // first. `transform` is appended only when it is non-zero, so an unrotated
    // monitor's line stays exactly the shape it was.
    function spec(m, res, hz, scale, transform, x, y, mirror) {
        var t = (transform === undefined || transform === null)
                ? page.transformOf(m) : Number(transform);
        var px = (x === undefined || x === null) ? Number(m.x) : Number(x);
        var py = (y === undefined || y === null) ? Number(m.y) : Number(y);
        var base = m.name + "," + res + "@" + hz + ","
                 + Math.round(px) + "x" + Math.round(py) + "," + Number(scale).toFixed(6);
        if (t > 0)
            base += ",transform," + t;
        var mir = (mirror === undefined || mirror === null) ? page.mirrorOf(m) : String(mirror || "");
        return mir !== "" ? base + ",mirror," + mir : base;
    }

    // Hyprland reports the current rotation as `transform` on the monitor
    // object. Older versions omit it entirely, and an absent field must read
    // as "not rotated" rather than as NaN — which would put the literal string
    // "transform,NaN" into a keyword and cost the monitor its mode.
    function transformOf(m) {
        var t = Number(m.transform);
        return isFinite(t) && t > 0 ? t : 0;
    }

    function currentSpec(m) {
        return page.spec(m, m.width + "x" + m.height,
                         Number(m.refreshRate).toFixed(2), m.scale,
                         page.transformOf(m));
    }

    // The NAME of the screen `m` shows a copy of, or "". Hyprland reports the source as its numeric
    // id ("mirrorOf": "0") while the monitor keyword takes a name, so an id is looked up in the list
    // (Q-010: read as a name, "0" matched no screen, so a mirrored screen looked un-mirrored here and
    // the next layout change was refused for "mirrors unknown output '0'").
    function mirrorOf(m) {
        var s = String((m && m.mirrorOf !== undefined && m.mirrorOf !== null) ? m.mirrorOf : "").trim();
        if (s === "" || s.toLowerCase() === "none" || s.toLowerCase() === "false")
            return "";
        for (var i = 0; i < page.monitors.length; ++i) {
            var o = page.monitors[i];
            if (o !== m && String(o.name || "") !== String(m.name || "")
                && (s === String(o.name || "") || s === String(o.id)))
                return String(o.name || "");
        }
        return "";
    }

    // a screen's size on the desk: its pixels over its scale, turned when the screen is turned a quarter, in whole
    // pixels (what the compositor lays out)
    function _turned(m) { return (page.transformOf(m) % 2) === 1; }
    function logicalW(m) {
        var s = Number(m.scale);
        return Math.max(1, Math.round(Number(page._turned(m) ? m.height : m.width) / (isFinite(s) && s > 0 ? s : 1)));
    }

    function logicalH(m) {
        var s = Number(m.scale);
        return Math.max(1, Math.round(Number(page._turned(m) ? m.width : m.height) / (isFinite(s) && s > 0 ? s : 1)));
    }

    function draftPos(m) {
        var name = String(m.name || "");
        var p = page.arrangeDraft[name];
        if (p !== undefined)
            return p;
        return { x: Math.round(Number(m.x) || 0), y: Math.round(Number(m.y) || 0) };
    }

    function setDraft(name, x, y) {
        var next = {};
        for (var k in page.arrangeDraft)
            next[k] = page.arrangeDraft[k];
        next[String(name)] = {
            x: Math.round(Number(x) / 20) * 20,
            y: Math.round(Number(y) / 20) * 20
        };
        page.arrangeDraft = next;
    }

    // display-stage-1212: the stage places a screen to the pixel (a docked edge must meet exactly); the 20 px grid
    // above stays for the keyboard
    function setDraftExact(name, x, y) {
        var next = {};
        for (var k in page.arrangeDraft)
            next[k] = page.arrangeDraft[k];
        next[String(name)] = { x: Math.round(Number(x)), y: Math.round(Number(y)) };
        page.arrangeDraft = next;
    }

    function draftRect(m) {
        var p = page.draftPos(m);
        return { x: p.x, y: p.y, w: page.logicalW(m), h: page.logicalH(m) };
    }
    function _overlap(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h; }
    function _touch(a, b) {
        var v = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y), h = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
        return ((a.x + a.w === b.x || b.x + b.w === a.x) && v > 0) || ((a.y + a.h === b.y || b.y + b.h === a.y) && h > 0);
    }
    // the screens that have a place of their own (one that shows a copy of another has none)
    function placedMonitors() {
        var out = [];
        for (var i = 0; i < page.monitors.length; ++i)
            if (page.mirrorOf(page.monitors[i]) === "") out.push(page.monitors[i]);
        return out;
    }
    // "" when every screen touches another and none overlap; "overlap" or "gap" otherwise. A gap is not a matter of
    // taste: the pointer cannot cross it. (`_draft` only makes a binding follow the staged layout.)
    function layoutProblem(_draft) {
        var ms = page.placedMonitors(), rs = [], i, j;
        for (i = 0; i < ms.length; ++i) rs.push(page.draftRect(ms[i]));
        if (rs.length < 2) return "";
        for (i = 0; i < rs.length; ++i)
            for (j = i + 1; j < rs.length; ++j)
                if (page._overlap(rs[i], rs[j])) return "overlap";
        var seen = [0], q = [0];
        while (q.length > 0) {
            i = q.pop();
            for (j = 0; j < rs.length; ++j)
                if (seen.indexOf(j) < 0 && page._touch(rs[i], rs[j])) { seen.push(j); q.push(j); }
        }
        return seen.length < rs.length ? "gap" : "";
    }
    // Put one screen against the nearest free side of another: no gap, no overlap, and it keeps as much of where it
    // was dropped as it can. Does nothing when it already touches a screen and overlaps none.
    function dockDraft(name) {
        var ms = page.placedMonitors(), me = null, others = [], i;
        for (i = 0; i < ms.length; ++i) {
            if (String(ms[i].name || "") === String(name)) me = ms[i];
            else others.push(page.draftRect(ms[i]));
        }
        if (!me || others.length === 0) return;
        var r = page.draftRect(me), free = true, joined = false;
        for (i = 0; i < others.length; ++i) {
            if (page._overlap(r, others[i])) free = false;
            if (page._touch(r, others[i])) joined = true;
        }
        if (free && joined) return;
        var best = null;
        function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }
        for (i = 0; i < others.length; ++i) {
            var o = others[i], ky = Math.min(40, r.h, o.h), kx = Math.min(40, r.w, o.w);
            var yy = clamp(r.y, o.y - r.h + ky, o.y + o.h - ky), xx = clamp(r.x, o.x - r.w + kx, o.x + o.w - kx);
            var cands = [{ x: o.x - r.w, y: yy }, { x: o.x + o.w, y: yy }, { x: xx, y: o.y - r.h }, { x: xx, y: o.y + o.h }];
            for (var c = 0; c < cands.length; ++c) {
                var t = { x: cands[c].x, y: cands[c].y, w: r.w, h: r.h }, ok = true;
                for (var n = 0; n < others.length; ++n) if (page._overlap(t, others[n])) ok = false;
                if (!ok) continue;
                var d = (t.x - r.x) * (t.x - r.x) + (t.y - r.y) * (t.y - r.y);
                if (!best || d < best.d) best = { x: t.x, y: t.y, d: d };
            }
        }
        if (best) page.setDraftExact(name, best.x, best.y);
    }
    // join every screen that stands apart or on another (the keyboard can leave them so)
    function dockAll() {
        var ms = page.placedMonitors();
        for (var pass = 0; pass < ms.length && page.layoutProblem(page.arrangeDraft) !== ""; ++pass)
            for (var i = 1; i < ms.length; ++i) page.dockDraft(ms[i].name);
        page.arrangeFrame = page.draftBounds();
    }

    function draftBounds() {
        var minX = 0, minY = 0, maxX = 1, maxY = 1;
        for (var i = 0; i < page.monitors.length; ++i) {
            var m = page.monitors[i];
            var p = page.draftPos(m);
            if (i === 0) {
                minX = p.x; minY = p.y;
                maxX = p.x + page.logicalW(m);
                maxY = p.y + page.logicalH(m);
            } else {
                minX = Math.min(minX, p.x);
                minY = Math.min(minY, p.y);
                maxX = Math.max(maxX, p.x + page.logicalW(m));
                maxY = Math.max(maxY, p.y + page.logicalH(m));
            }
        }
        return { minX: minX, minY: minY,
                 w: Math.max(1, maxX - minX), h: Math.max(1, maxY - minY) };
    }

    function resetArrangement() {
        var next = {};
        for (var i = 0; i < page.monitors.length; ++i) {
            var m = page.monitors[i];
            next[String(m.name || "")] = {
                x: Math.round(Number(m.x) || 0),
                y: Math.round(Number(m.y) || 0)
            };
        }
        page.arrangeDraft = next;
        page.arrangeFrame = page.draftBounds();
        if (page.arrangePicked === "" && page.monitors.length > 0)
            page.arrangePicked = String(page.monitors[0].name || "");
    }

    function arrangementDirty() {
        for (var i = 0; i < page.monitors.length; ++i) {
            var m = page.monitors[i];
            var p = page.draftPos(m);
            if (Math.round(Number(m.x) || 0) !== p.x
                || Math.round(Number(m.y) || 0) !== p.y)
                return true;
        }
        return false;
    }

    function plannedMonitors() {
        var out = [];
        for (var i = 0; i < page.monitors.length; ++i) {
            var m = page.monitors[i];
            var p = page.draftPos(m);
            var row = {};
            for (var k in m)
                row[k] = m[k];
            row.x = p.x;
            row.y = p.y;
            row.mirrorOf = page.mirrorOf(m) !== "" ? page.mirrorOf(m) : "none";   // by name (see mirrorOf)
            out.push(row);
        }
        return out;
    }

    function monitorOptions() {
        var out = [];
        for (var i = 0; i < page.monitors.length; ++i) {
            var m = page.monitors[i];
            out.push({ value: String(m.name || ""),
                       label: String(m.name || "DISPLAY"),
                       sub: String(m.description || "") });
        }
        return out;
    }

    function monitorByName(name) {
        var want = String(name || "");
        for (var i = 0; i < page.monitors.length; ++i)
            if (String(page.monitors[i].name || "") === want)
                return page.monitors[i];
        return null;
    }

    function pickedMonitor() {
        for (var i = 0; i < page.monitors.length; ++i)
            if (String(page.monitors[i].name || "") === page.arrangePicked)
                return page.monitors[i];
        return page.monitors.length > 0 ? page.monitors[0] : null;
    }

    function pickedMirrorMonitor() {
        var m = page.monitorByName(page.mirrorPicked);
        return m ? m : (page.monitors.length > 0 ? page.monitors[0] : null);
    }

    function draftLabel() {
        var m = page.pickedMonitor();
        if (!m)
            return "—";
        var p = page.draftPos(m);
        return p.x + "×" + p.y;
    }

    function resetMirrorDraft() {
        var pick = "";
        for (var i = 0; i < page.monitors.length; ++i) {
            if (page.mirrorOf(page.monitors[i]) !== "") {
                pick = String(page.monitors[i].name || "");
                break;
            }
        }
        if (pick === "" && page.monitors.length > 0)
            pick = String(page.monitors[Math.min(1, page.monitors.length - 1)].name || "");
        page.mirrorPicked = pick;
        var m = page.pickedMirrorMonitor();
        page.mirrorDraftSource = m ? page.mirrorOf(m) : "";
    }

    function mirrorSourceOptions(name) {
        var out = [{ value: "", label: qsTr("Extend normally"),
                     sub: qsTr("Each screen has its own desktop") }];
        var picked = String(name || "");
        for (var i = 0; i < page.monitors.length; ++i) {
            var m = page.monitors[i];
            var n = String(m.name || "");
            if (n === "" || n === picked)
                continue;
            out.push({ value: n,
                       label: qsTr("Mirror %1").arg(n),
                       sub: page.modeLabel(m) });
        }
        return out;
    }

    function modeLabel(m) {
        if (!m)
            return "—";
        return String(m.name || "DISPLAY") + " · " + m.width + "×" + m.height
             + " @ " + Math.round(Number(m.refreshRate) || 0) + " Hz";
    }

    function mirrorDetail() {
        var out = page.pickedMirrorMonitor();
        var src = page.monitorByName(page.mirrorDraftSource);
        if (page.monitors.length < 2)
            return qsTr("Mirroring needs two connected outputs.");
        if (!out)
            return qsTr("Pick the output that should become the duplicate.");
        if (!src)
            return qsTr("This output stays extended, with its own desktop area.");
        var same = Number(out.width) === Number(src.width)
                && Number(out.height) === Number(src.height);
        if (same)
            return String(out.name) + " shows " + String(src.name)
                 + " at the same pixel size.";
        return String(out.name) + " keeps its " + out.width + "×" + out.height
             + " monitor mode, but its desktop is constrained to " + String(src.name) + "'s "
             + src.width + "×" + src.height + " mirror image; expect scaling or letterboxing, not native detail.";
    }

    function mirrorPlannedMonitors() {
        var out = [];
        var picked = String(page.mirrorPicked || "");
        var source = String(page.mirrorDraftSource || "");
        for (var i = 0; i < page.monitors.length; ++i) {
            var m = page.monitors[i];
            var row = {};
            for (var k in m)
                row[k] = m[k];
            var name = String(row.name || "");
            var was = page.mirrorOf(m);                                  // by name (see mirrorOf)
            row.mirrorOf = was !== "" ? was : "none";
            if (name === picked) {
                row.mirrorOf = source !== "" ? source : "none";
                if (source === "" && was !== "") {
                    // back to a desktop of its own: to the right of the others. While it mirrored it
                    // sat at its source's position, and extending it there would lay one over the other.
                    var right = 0, top = null, placed = page.placedMonitors();
                    for (var j = 0; j < placed.length; ++j) {
                        var o = placed[j];
                        right = Math.max(right, Math.round(Number(o.x) + page.logicalW(o)));
                        top = top === null ? Math.round(Number(o.y)) : Math.min(top, Math.round(Number(o.y)));
                    }
                    row.x = right;
                    row.y = top === null ? 0 : top;
                }
            } else if (source !== "" && name === source && was === picked)
                row.mirrorOf = "none";
            out.push(row);
        }
        return out;
    }

    function mirrorDirty() {
        var m = page.pickedMirrorMonitor();
        return !!m && page.mirrorOf(m) !== String(page.mirrorDraftSource || "");
    }

    function timeLabel(v) {
        var n = Math.round(Number(v));
        if (!isFinite(n))
            n = 0;
        n = ((n % 1440) + 1440) % 1440;
        var h = Math.floor(n / 60);
        var m = n % 60;
        return (h < 10 ? "0" : "") + h + ":" + (m < 10 ? "0" : "") + m;
    }

    function defaultIccOutput() {
        var stored = SettingsStore.stringValue("display_icc_output", "");
        if (stored !== "")
            return stored;
        var picked = page.pickedMonitor();
        return picked ? String(picked.name || "") : "";
    }

    property string iccDraftOutput: SettingsStore.stringValue("display_icc_output", "")
    property string iccDraftProfile: SettingsStore.stringValue("display_icc_profile", "")

    function iccProfileOptions() {
        var out = [{ value: "", label: qsTr("System default"),
                     sub: qsTr("Use the screen's own colours") }];
        for (var i = 0; i < page.iccProfiles.length; ++i) {
            var p = page.iccProfiles[i];
            out.push({ value: String(p.path || ""),
                       label: String(p.label || p.path || ""),
                       sub: String(p.where || "") });
        }
        return out;
    }

    function iccDirty() {
        return page.iccDraftOutput !== SettingsStore.stringValue("display_icc_output", "")
            || page.iccDraftProfile !== SettingsStore.stringValue("display_icc_profile", "");
    }

    function saveIccDraft() {
        var out = page.iccDraftOutput !== "" ? page.iccDraftOutput : page.defaultIccOutput();
        if (out === "")
            return;
        SettingsStore.setValues({
            "display_icc_output": out,
            "display_icc_profile": page.iccDraftProfile
        });
    }

    function applyArrangement() {
        if (!page.arrangementDirty())
            return;
        page.change(qsTr("display layout"), page.monitors,
                    ["env", page.execPath, "nyxus-monitor-plan",
                     "--apply", "--monitors", JSON.stringify(page.plannedMonitors())]);
    }

    function applyMirror() {
        if (!page.mirrorDirty())
            return;
        page.change(qsTr("display mirror"), page.monitors,
                    ["env", page.execPath, "nyxus-monitor-plan",
                     "--apply", "--monitors", JSON.stringify(page.mirrorPlannedMonitors())]);
    }

    function applySpec(m, s) {
        // Phase 10: through HyprCompat — `hyprctl keyword monitor` is gone in 0.57 (hl.monitor{} there).
        page.change(m.name, [m], HyprCompat.batchCommand("keyword monitor " + s));
    }

    // ── one change, with its way back in place first (B5) ───────────────
    // `touched` is the screens the change can alter, `argv` the command that makes it.
    function change(label, touched, argv) {
        if (guard.running || actor.running || takeBack.running)
            return;
        // A second change before the first was confirmed goes back past both: a screen that is already waiting
        // for Keep keeps the layout it had before the first one, never the one nobody has said yes to.
        var back = page.previousSpecs.slice();
        for (var i = 0; i < touched.length; ++i) {
            var s = page.currentSpec(touched[i]);
            var name = s.split(",")[0] + ",";
            if (!back.some(function (b) { return b.indexOf(name) === 0; }))
                back.push(s);
        }
        guard.label = label;
        guard.back = back;
        guard.change = argv;
        guard.file = Quickshell.env("XDG_RUNTIME_DIR") + "/nyxus-display-undo." + Date.now();
        // $1 the ticket of the change this one replaces, then: the waiting script, its ticket, its seconds, the way
        // back. It waits two seconds longer than the page counts, so the page's own Undo is the one people see.
        guard.command = ["sh", "-c",
            'old="$1"; shift; : > "$2" || exit 1; '
          + 'setsid -f sh -c "$@" </dev/null >/dev/null 2>&1 || { rm -f "$2"; exit 1; }; '
          + '[ -z "$old" ] || rm -f "$old"',
            "guard", page.ticket,
            'sleep "$1"; shift; rm "$0" && exec "$@"', guard.file, String(page.confirmSecs + 2)]
            .concat(page.wayBack(back));
        guard.running = true;
    }
    function wayBack(specs) {               // 0.56 keywords or 0.57 hl.monitor (Phase 10)
        return HyprCompat.batchCommand(specs.map(function (s) { return "keyword monitor " + s; }).join(" ; "));
    }
    // Undo, as a command that also works without this page: nothing at all when Keep or the guard was first.
    function undoCommand() {
        return ["sh", "-c", 'rm "$0" 2>/dev/null || exit 0; exec "$@"', page.ticket].concat(page.wayBack(page.previousSpecs));
    }

    Process {
        id: guard
        property string label: ""
        property string file: ""
        property var back: []
        property var change: []
        running: false
        onExited: function (code) {
            page.problem(code, qsTr("The screen change was not accepted."));
            if (code !== 0)
                return;                     // no way back, so nothing is changed
            page.ticket = guard.file;
            page.previousSpecs = guard.back;
            page.pendingMonitor = guard.label;
            page.countdown = page.confirmSecs;
            revert.restart();
            // `timeout`: a change that hangs is ended before the way back runs, so it cannot land after it
            actor.command = ["timeout", "10"].concat(guard.change);
            actor.running = true;
        }
    }

    // Persisting is deliberately tied to Keep, never to applySpec. `hyprctl
    // keyword` is a runtime change; if it were written out as soon as it was
    // applied, a mode that left the screen unreadable would be saved a moment
    // before the countdown put it back — and the next boot would land on the
    // unreadable one with no countdown to rescue it.
    // B5: `setsid -f -w` keeps the saving alive when the page goes right after Keep, and still brings its result here.
    Process {
        id: saver
        property string file: ""
        running: false
        command: ["sh", "-c", 'exec setsid -f -w sh -c \'rm "$0" && exec "$@"\' "$@"', "save", saver.file, "env", page.execPath, "nyxus-monitor-save"]   // TRK-3435 (one line: the image's command guard reads line by line)
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") {
                    page.lastError = m;
                    console.warn("Display: could not persist monitor layout: " + m);
                }
            }
        }
        onExited: function (code) { page.problem(code, qsTr("Could not save the screen layout for the next sign-in.")); }
    }

    function answered() {
        revert.stop();
        page.undoWanted = false;
        page.pendingMonitor = "";
        page.previousSpecs = [];
        page.ticket = "";
        page.countdown = 0;
    }

    function keep() {
        if (page.ticket === "" || saver.running)
            return;
        saver.file = page.ticket;
        page.answered();
        saver.running = true;
    }

    function undo() {
        if (page.ticket === "" || takeBack.running)
            return;
        revert.stop();
        page.countdown = 0;
        page.undoWanted = actor.running;    // the change is still being made: back as soon as it is (actor below)
        if (page.undoWanted)
            return;
        takeBack.command = page.undoCommand();
        page.answered();
        takeBack.running = true;
    }

    Process {
        id: takeBack
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") {
                    page.lastError = m;
                    console.warn("Display: " + m);
                }
            }
        }
        onRunningChanged: if (!takeBack.running) page.probe()
        onExited: function (code) { page.problem(code, qsTr("The screen change was not accepted.")); }
    }

    // Esc is the answer "no" while the page asks. It used to leave the page, and the countdown went with it.
    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: page.visible && page.pendingMonitor !== ""
        onActivated: page.undo()
    }
    // The page goes (another page, Settings let go): nobody said yes, so back at once, from a process of its own. While
    // the change is still being made the guard does it instead, when its time is up.
    Component.onDestruction: {
        if (page.ticket !== "" && !actor.running)
            Quickshell.execDetached(page.undoCommand());
    }

    // One tick a second while a change is unconfirmed, and NOT running
    // otherwise — a timer that ticks forever on a settings page is a timer
    // that ticks forever on the desktop.
    Timer {
        id: revert
        interval: 1000
        repeat: true
        running: false
        onTriggered: {
            page.countdown -= 1;
            if (page.countdown <= 0)
                page.undo();
        }
    }

    // Distinct resolutions the panel reports, biggest first — the order a
    // person scans. Hyprland gives `availableModes` as "1920x1080@60.00Hz".
    function resolutions(m) {
        var seen = {};
        var out = [];
        var modes = m.availableModes || [];
        for (var i = 0; i < modes.length; ++i) {
            var r = String(modes[i]).split("@")[0];
            if (r === "" || seen[r])
                continue;
            seen[r] = true;
            out.push(r);
        }
        if (!seen[m.width + "x" + m.height])
            out.unshift(m.width + "x" + m.height);
        out.sort(function (a, b) {
            return (parseInt(b, 10) || 0) - (parseInt(a, 10) || 0);
        });
        // the VALUE stays "1920x1080" (it is what the compositor is told); the label is typeset
        return out.map(function (r) { return { value: r, label: String(r).replace("x", " × ") }; });
    }

    // Refresh rates available AT the resolution currently set. Offering 144 Hz
    // from a mode list that only supports it at a lower resolution is the same
    // black-screen failure as offering an impossible resolution.
    function rates(m) {
        var cur = m.width + "x" + m.height;
        var seen = {};
        var out = [];
        var modes = m.availableModes || [];
        for (var i = 0; i < modes.length; ++i) {
            var parts = String(modes[i]).split("@");
            if (parts[0] !== cur)
                continue;
            var hz = parts[1] ? parts[1].replace("Hz", "") : "";
            if (hz === "" || seen[hz])
                continue;
            seen[hz] = true;
            out.push(hz);
        }
        if (out.length === 0)
            out.push(Number(m.refreshRate).toFixed(2));
        out.sort(function (a, b) { return parseFloat(b) - parseFloat(a); });
        return out.map(function (hz) {
            return { value: hz, label: Math.round(parseFloat(hz)) + " Hz" };
        });
    }

    // Scales this panel can actually take.
    //
    // Hyprland requires WIDTH/SCALE and HEIGHT/SCALE to BOTH come out whole;
    // anything else is refused with "failed to find a clean divisor" and the
    // monitor keeps its old scale. Which scales qualify depends entirely on
    // the resolution, so a fixed list is a list of traps on some hardware —
    // 125% is invalid on a 1366×768 panel, and 225% is invalid on a 4K one.
    // That second case is not hypothetical: it is why the media app had to be
    // launched with QT_SCALE_FACTOR=2.25 by hand instead of the display simply
    // being scaled.
    //
    // Same doctrine as `resolutions()` above — offer only what the hardware
    // will accept.
    function scaleOptions(m) {
        var w = Number(m.width);
        var h = Number(m.height);
        var cur = Number(m.scale);
        var cand = [1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 3];
        var out = [];
        var seen = {};

        function clean(s) {
            if (!(s > 0) || !isFinite(w) || !isFinite(h) || w <= 0 || h <= 0)
                return false;
            var a = w / s;
            var b = h / s;
            return Math.abs(a - Math.round(a)) < 1e-6
                && Math.abs(b - Math.round(b)) < 1e-6;
        }

        function add(s) {
            var key = Number(s).toFixed(6);
            if (seen[key])
                return;
            seen[key] = true;
            out.push({ value: key, label: Math.round(s * 100) + "%" });
        }

        for (var i = 0; i < cand.length; ++i)
            if (clean(cand[i]))
                add(cand[i]);

        // Whatever the monitor is on right now must always be selectable, even
        // if it came from a hand-edited config and is not one of ours.
        // A picker whose current value is absent reads as "no scale set".
        if (isFinite(cur) && cur > 0)
            add(cur);

        out.sort(function (a, b) {
            return parseFloat(a.value) - parseFloat(b.value);
        });
        return out;
    }

    // ── v2 instrument: the focused panel, live from `hyprctl monitors -j` ──
    readonly property var instMon: {
        var ms = page.monitors || [];
        for (var i = 0; i < ms.length; ++i)
            if (ms[i] && ms[i].focused)
                return ms[i];
        return ms.length > 0 ? ms[0] : null;
    }

    // ══ DISPLAYS ═══════════════════════════════════════════════════════
    // Redesign build phase 2026-11-28, the approved Display page
    // (.preview-home/shell/StSettingsDisplay.qml): the page opens on its displays, one
    // row each - what it is, its mode, and a chip on the one the controls below act on.
    // This one section replaces two things: the PANEL hero (jumbo resolution / refresh /
    // scale / brightness read-outs) and the MONITORS grid of tiles. Every figure the
    // hero showed is in the row's caption, except brightness, which is the Brightness
    // row's own read-out further down.
    // ══ settings-hub-1211 · THE HERO (black from the glass): the screen itself, and its brightness under your hand ══
    property int heroBright: -1          // what the slider was last let go at (the helper's own reading until then)
    readonly property int brightNow: page.heroBright >= 0 ? page.heroBright : Math.round(SettingsStore.numberValue("display_brightness", 80))
    readonly property bool nightOn: page.hasSunset && SettingsStore.boolValue("display_nightlight", false)
    function inches(m) { var w = Number(m.physicalWidth || 0), h = Number(m.physicalHeight || 0); return w > 0 && h > 0 ? Math.sqrt(w * w + h * h) / 25.4 : 0; }
    function density(m) { var d = page.inches(m); return d > 0 ? Math.round(Math.sqrt(m.width * m.width + m.height * m.height) / d) : 0; }
    function shape(m) { var r = m.width / m.height, n = [["16:10", 1.6], ["16:9", 16 / 9], ["21:9", 64 / 27], ["32:9", 32 / 9], ["3:2", 1.5], ["4:3", 4 / 3], ["5:4", 1.25]], b = n[0];
        for (var i = 1; i < n.length; i++) if (Math.abs(n[i][1] - r) < Math.abs(b[1] - r)) b = n[i]; return Math.abs(b[1] - r) < 0.04 ? b[0] : ""; }
    function topRate(m) { var a = m.availableModes || [], t = 0; for (var i = 0; i < a.length; i++) { var x = /^(\d+)x(\d+)@([\d.]+)/.exec(a[i]); if (x && Number(x[1]) === m.width && Number(x[2]) === m.height) t = Math.max(t, Number(x[3])); } return Math.round(t); }
    function niceName(m) { return /^eDP/.test(String(m.name)) ? qsTr("Built-in display") : String(m.description || "").replace(/\s*\(.*\)$/, "") !== "" ? String(m.description).replace(/\s*\(.*\)$/, "") : String(m.name); }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            id: dispHero
            readonly property var m: page.instMon
            artItem: Component { Item {
                SetHeroArt { anchors.centerIn: parent; width: Math.min(parent.width, 112); height: width * 1.2; kind: "monitor"
                    Column { x: 0; width: parent.width; y: parent.height * 0.36; spacing: 1
                        MbT { anchors.horizontalCenter: parent.horizontalCenter; px: 17; tone: 0; font.family: Theme.fUiTitle; font.weight: Font.Light; text: dispHero.m ? String(dispHero.m.width) : "—" }
                        MbT { anchors.horizontalCenter: parent.horizontalCenter; px: 10; tone: 2; text: dispHero.m ? "× " + dispHero.m.height : "" } } }
            } }
            title: m ? page.niceName(m) : page.probed ? qsTr("No display answered") : qsTr("Display")
            status: !page.probed ? qsTr("Reading") : !m ? qsTr("Not readable") : page.monitors.length > 1 ? qsTr("%1 displays").arg(page.monitors.length) : qsTr("Primary")
            statusTone: m ? "ok" : "dim"
            sub: !page.probed ? qsTr("Asking the desktop about its screens…") : !m ? qsTr("The desktop gave no list of screens. It may not be running under Hyprland.")
                 : [String(m.name), String((m.make || "") + " " + (m.model || "")).trim(), page.inches(m) > 0 ? qsTr("%1 inch").arg(page.inches(m).toFixed(1)) : "", page.shape(m)].filter(function (x) { return x !== ""; }).join(" · ")
            reads: !m ? [] : [
                { label: qsTr("Resolution"), value: m.width + "×" + m.height, words: true, note: page.density(m) > 0 ? qsTr("%1 dots an inch").arg(page.density(m)) : "" },
                { label: qsTr("Refresh"), value: String(Math.round(m.refreshRate)), unit: "Hz", frac: page.topRate(m) > 0 ? Math.min(1, m.refreshRate / page.topRate(m)) : -1, note: page.topRate(m) > Math.round(m.refreshRate) ? qsTr("goes up to %1").arg(page.topRate(m)) : qsTr("the fastest it has") },
                { label: qsTr("Size"), value: String(Math.round(Number(m.scale) * 100)), unit: "%", note: qsTr("looks like %1 × %2").arg(Math.round(m.width / m.scale)).arg(Math.round(m.height / m.scale)) },
                { label: qsTr("Night light"), value: !page.hasSunset ? qsTr("Not here") : page.nightOn ? qsTr("On") : qsTr("Off"), note: !page.hasSunset ? qsTr("needs wlsunset") : page.nightOn ? qsTr("warmer colours") : qsTr("daylight colours") } ]
            live: RowLayout {
                visible: page.hasBacklight
                Layout.fillWidth: true; spacing: Theme.s4
                SetDisc { Layout.preferredWidth: 32; Layout.preferredHeight: 32; size: 32; glyph: "sun" }
                SetSlider { Layout.fillWidth: true; Layout.preferredWidth: 200; key: "display_brightness"; tone: page.tone; from: 5; to: 100; snap: 5; defaultValue: 80; suffix: "%"; live: false
                    onReleased: function (v) { if (bright.running) return; page.heroBright = Math.round(v); bright.command = ["env", page.execPath, "nyxus-brightness", "set", String(Math.round(v))]; bright.running = true; } }
            }
            SetButton { visible: page.hasSunset; text: page.nightOn ? qsTr("Night light off") : qsTr("Night light on"); icon: "moon"; onClicked: { SettingsStore.setValue("display_nightlight", !page.nightOn); page.applyNight(!page.nightOn); } }
            SetButton { text: qsTr("Text size"); icon: "type"; onClicked: Bus.openSettings("fonts") }
            SetButton { text: qsTr("Wallpaper"); icon: "img"; onClicked: Bus.openSettings("wallpaper") }
        }
    }
    SetCard {
        visible: !Theme.mxBleed || page.monitors.length > 1 || tvRow.wanted    // (a lone screen that is the television: see tvRow)
        heading: qsTr("Displays")
        // no chip when none answered: the one row below says so ("0 displays" said it twice)
        summary: !page.probed || page.monitors.length === 0 ? ""
                 : (page.monitors.length === 1 ? qsTr("1 display") : qsTr("%1 displays").arg(page.monitors.length))
        tone: page.tone

        Repeater {
            model: page.monitors
            delegate: SetRow {
                id: monRow
                required property var modelData
                required property int index
                readonly property bool picked: page.arrangePicked === "" ? monRow.index === 0
                                               : String(monRow.modelData.name || "") === page.arrangePicked
                // T-0166: the laptop's own screen is the laptop, any other is a display
                disc: /^(eDP|LVDS|DSI)/i.test(String(monRow.modelData.name || "")) ? "computer-laptop" : "video-display"
                title: String(monRow.modelData.name || qsTr("Display"))
                sub: (monRow.modelData.description && String(monRow.modelData.description) !== ""
                      ? String(monRow.modelData.description).replace(/\s*\(.*\)$/, "") + " · " : "")
                     + monRow.modelData.width + " × " + monRow.modelData.height
                     + " · " + Math.round(monRow.modelData.refreshRate) + " Hz"
                     + (Number(monRow.modelData.scale) !== 1
                        ? " · " + qsTr("scale %1×").arg(String(Number(monRow.modelData.scale).toFixed(2)).replace(/0+$/, "").replace(/\.$/, ""))
                        : "")
                chip: monRow.picked ? (page.monitors.length > 1 ? qsTr("Selected") : qsTr("Primary")) : ""
                chipTone: "ok"
                implicitHeight: Theme.gramRowHero
                navigates: page.monitors.length > 1
                chevron: false
                onActivated: page.arrangePicked = String(monRow.modelData.name || "")
            }
        }
        // empty state: no display answered the probe
        SetRow {
            visible: page.probed && page.monitors.length === 0
            disc: "video-display"
            title: qsTr("No display found")
            // the one empty state of the page (Resolution and refresh said it a second time)
            sub: qsTr("No screen answered · the desktop may not be running under Hyprland")
        }
        // ── which screen is the television (12-18) ──
        // `tv_screen` had to be typed into settings.json by hand. Prefs.isTvName is what it feeds: the taskbar, its
        // seam and the widgets stay off the screen named here, and off no other (the old Ten-Foot Mode switch, which
        // took them off every HDMI screen, is gone). The menu shows what is TRUE now, and a choice always writes a
        // plain answer: an output's name, or "none". A named screen that is unplugged stays in the list, marked, so it is not lost.
        // The laptop's own panel is never offered, and with one screen the row is only there to undo a choice:
        // a television that is the ONLY screen would leave no taskbar anywhere.
        SetRow {
            id: tvRow
            visible: tvRow.wanted
            readonly property bool wanted: page.monitors.length > 1 || (page.monitors.length === 1 && tvRow.current !== "none")
            icon: "display"
            title: qsTr("This screen is a TV")
            sub: qsTr("The taskbar and widgets stay off the screen you choose")
            readonly property string named: Prefs.tvScreen.toLowerCase() === "none" ? "" : Prefs.tvScreen
            readonly property string current: {
                var mons = page.monitors;
                for (var i = 0; i < mons.length; i++)
                    if (Prefs.isTvName(String(mons[i].name || ""))) return String(mons[i].name);
                return tvRow.named !== "" ? tvRow.named : "none";
            }
            readonly property var options: {
                var out = [{ value: "none", label: qsTr("None") }], mons = page.monitors, seen = false;
                for (var i = 0; i < mons.length; i++) {
                    var n = String(mons[i].name || "");
                    if (n === "") continue;
                    if (n === tvRow.named) seen = true;
                    else if (/^(eDP|LVDS|DSI)/.test(n)) continue;
                    var nice = page.niceName(mons[i]);
                    out.push({ value: n, label: n, sub: nice !== n ? nice : "" });
                }
                if (tvRow.named !== "" && !seen) out.push({ value: tvRow.named, label: tvRow.named, sub: tvRow.unplugged });
                return out;
            }
            // said in code, not as a row's own caption: it is one option's second line, not something to search for
            readonly property string unplugged: { return qsTr("Not connected"); }

            SetChoice {
                tone: page.tone
                segmentLimit: 0     // a menu: the list is as long as the screens that are plugged in
                value: tvRow.current
                options: tvRow.options
                onChosen: function (v) { SettingsStore.setValue("tv_screen", String(v)); }
            }
        }
    }


    // ══ CONFIRMATION ═══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Keep this display setting?")
        tone: page.tone
        visible: page.pendingMonitor !== ""
        note: qsTr("If you cannot read this, wait. The previous setting comes back on its own.")

        SetRow {
            title: qsTr("Going back in ") + page.countdown + (page.countdown === 1 ? qsTr(" second") : qsTr(" seconds"))
            sub: qsTr("The new ") + page.pendingMonitor + qsTr(" is in use · keep it or undo")

            RowLayout {
                spacing: Theme.s4
                SetButton {
                    text: qsTr("Keep")
                    tone: page.tone
                    onClicked: page.keep()
                }
                SetButton {
                    text: qsTr("Undo")
                    tone: page.tone
                    onClicked: page.undo()
                }
            }
        }
    }

    // TRK-4300 (2026-11-20): cards ordered for a one-monitor laptop —
    // brightness & night light first, then the panel's own mode, then the
    // multi-monitor cards, then the rest. Pure reorder: nothing on this
    // page reads sibling order (the reset row stays last for gate 13r81).

    // Display has no destructive SetButton (Keep/Undo are confirm, not
    // destroy). Magma danger lives on SetButton in Usb / Bluetooth /
    // Printers / Updates. Capture is the flyout (`SidePanel.qml`) — not
    // this page, not this lane.
    SetCard {
        heading: qsTr("Resolution and refresh")
        tone: page.tone
        // with no screen this section has no rows; hidden, it leaves no blank gap in the column
        visible: page.monitors.length > 0
        note: page.lastError !== "" ? page.lastError
              : qsTr("Only the modes your display supports are offered. A change is "
                     + "undone automatically if you do not confirm it.")

        Repeater {
            model: page.monitors

            delegate: SetRow {
                id: res
                required property var modelData
                title: qsTr("Resolution")
                sub: qsTr("Size of the picture on %1").arg(String(modelData.name))

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    options: page.resolutions(res.modelData)
                    value: res.modelData.width + "x" + res.modelData.height
                    onChosen: function (v) {
                        page.applySpec(res.modelData,
                            page.spec(res.modelData, v,
                                      Number(res.modelData.refreshRate).toFixed(2),
                                      res.modelData.scale));
                    }
                }
            }
        }

        Repeater {
            model: page.monitors

            delegate: SetRow {
                id: rate
                required property var modelData
                icon: "refresh"      // the approved row wears the refresh arrow (the title's last word, "rate", picked a bolt)
                title: qsTr("Refresh rate")
                sub: qsTr("How often the screen redraws")

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0     // approved: Refresh rate is the value pill (a list of Hz), Scale is the chips
                    options: page.rates(rate.modelData)
                    value: Number(rate.modelData.refreshRate).toFixed(2)
                    onChosen: function (v) {
                        page.applySpec(rate.modelData,
                            page.spec(rate.modelData,
                                      rate.modelData.width + "x" + rate.modelData.height,
                                      v, rate.modelData.scale));
                    }
                }
            }
        }

        Repeater {
            model: page.monitors

            delegate: SetRow {
                id: sc
                required property var modelData
                title: qsTr("Scale")
                sub: Theme.mxBleed ? qsTr("Size of text and apps") : qsTr("Make text and apps larger or smaller")

                SetChoice {
                    tone: page.tone
                    segmentLimit: 6
                    value: Number(sc.modelData.scale).toFixed(6)
                    options: page.scaleOptions(sc.modelData)
                    onChosen: function (v) {
                        page.applySpec(sc.modelData,
                            page.spec(sc.modelData,
                                      sc.modelData.width + "x" + sc.modelData.height,
                                      Number(sc.modelData.refreshRate).toFixed(2), v));
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Colour and comfort")
        tone: page.tone
        note: page.hasSunset
              ? qsTr("Night light warms the screen colours. It is the same switch as in the flyout.")
              : qsTr("Night light needs the wlsunset package. Without it the switch stays off.")

        SetRow {
            title: qsTr("Brightness")
            sub: page.backlightDevice !== ""
                 ? qsTr("How bright the built-in screen is")
                 : qsTr("This machine reports no backlight")
            // TRK-980: the row says so when there is no backlight, instead
            // of a slider that writes to nothing. The reason is the helper's
            // own stderr line (e.g. "no backlight on this machine (class
            // backlight lists: nothing)"), not a string typed here.
            visible: available && !Theme.mxBleed          // (the hero holds the brightness)
            available: page.hasBacklight
            unavailableReason: page.backlightReason !== ""
                               ? page.backlightReason
                               : qsTr("This computer has no controllable backlight")

            SetSlider {
                key: "display_brightness"
                width: 250
                tone: page.tone
                from: 5; to: 100; snap: 5; defaultValue: 80
                suffix: "%"
                // Applied on release rather than continuously: the helper is
                // a subprocess, and a drag that spawns one per step is the
                // hyprlock failure again.
                live: false
                onReleased: function (v) {
                    if (bright.running)
                        return;
                    // One writer for every surface (flyout too): the helper
                    // picks the device, clamps, and logs what it did.
                    bright.command = ["env", page.execPath,   // TRK-3435
                        "nyxus-brightness", "set", String(Math.round(v))];
                    bright.running = true;
                }
            }
        }

        SetRow {
            title: qsTr("Night light")
            sub: qsTr("Warmer colours") + " · "
                 + (SettingsStore.boolValue("display_nightlight", false) ? qsTr("on") : qsTr("off"))
            available: page.hasSunset
            unavailableReason: qsTr("Night light needs the wlsunset package")
            SetSwitch {
                key: "display_nightlight"
                defaultValue: false
                tone: page.tone
                onToggled: function (v) { page.applyNight(v); }
            }
        }

        SetRow {
            title: qsTr("Warmth")
            sub: qsTr("Lower is warmer · 6500 K is daylight, 4000 K is a warm room")
            available: page.hasSunset
                       && SettingsStore.boolValue("display_nightlight", false)
            unavailableReason: page.hasSunset ? qsTr("Turn on Night light first")
                                              : qsTr("Night light needs the wlsunset package")

            SetSlider {
                key: "display_temp"
                width: 250
                tone: page.tone
                from: 2500; to: 6500; snap: 100; defaultValue: 4000
                suffix: " K"
                live: false
                onReleased: function () {
                    if (SettingsStore.boolValue("display_nightlight", false))
                        page.applyNight(true);
                }
            }
        }

        SetRow {
            title: qsTr("When")
            sub: qsTr("Evenings run 8 pm to 6 am · Custom uses your own hours")
            available: page.hasSunset
                       && SettingsStore.boolValue("display_nightlight", false)
            unavailableReason: page.hasSunset ? qsTr("Turn on Night light first")
                                              : qsTr("Night light needs the wlsunset package")

            SetChoice {
                key: "display_nightlight_when"
                defaultValue: "now"
                tone: page.tone
                options: [
                    { value: "now",      label: qsTr("Always") },
                    { value: "evening",  label: qsTr("Evenings") },
                    { value: "custom",   label: qsTr("Custom") }
                ]
                onChosen: function () {
                    if (SettingsStore.boolValue("display_nightlight", false))
                        page.applyNight(true);
                }
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("Warm from")
            sub: qsTr("When the warmer colours start")
            visible: SettingsStore.stringValue("display_nightlight_when", "now") === "custom"
            available: page.hasSunset
                       && SettingsStore.boolValue("display_nightlight", false)
            unavailableReason: page.hasSunset ? qsTr("Turn on Night light first")
                                              : qsTr("Night light needs the wlsunset package")

            SetSlider {
                key: "display_nightlight_start"
                width: 250
                tone: page.tone
                from: 0; to: 1435; snap: 15; defaultValue: 1200
                live: false
                format: function (v) { return page.timeLabel(v); }
                onReleased: function () {
                    if (SettingsStore.boolValue("display_nightlight", false))
                        page.applyNight(true);
                }
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("Cool again")
            sub: qsTr("When the colours go back to normal")
            visible: SettingsStore.stringValue("display_nightlight_when", "now") === "custom"
            available: page.hasSunset
                       && SettingsStore.boolValue("display_nightlight", false)
            unavailableReason: page.hasSunset ? qsTr("Turn on Night light first")
                                              : qsTr("Night light needs the wlsunset package")

            SetSlider {
                key: "display_nightlight_end"
                width: 250
                tone: page.tone
                from: 0; to: 1435; snap: 15; defaultValue: 360
                live: false
                format: function (v) { return page.timeLabel(v); }
                onReleased: function () {
                    if (SettingsStore.boolValue("display_nightlight", false))
                        page.applyNight(true);
                }
            }
        }

        SetRow {
            title: qsTr("ICC display")
            sub: qsTr("Which screen gets the profile")
            available: page.iccAvailable && page.monitors.length > 0
            unavailableReason: page.iccReason !== "" ? page.iccReason
                               : qsTr("Colour profiles need the colormgr package, which is missing")

            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.iccDraftOutput !== "" ? page.iccDraftOutput
                                                   : page.defaultIccOutput()
                options: page.monitorOptions()
                onChosen: function (v) { page.iccDraftOutput = String(v); }
            }
        }

        SetRow {
            icon: "brush"            // a colour profile: the colour glyph, as on the row above it
            title: qsTr("ICC profile")
            sub: page.iccProfiles.length > 0
                 ? qsTr("Colour profiles found on this computer")
                 : qsTr("No colour profile files were found")
            available: page.iccAvailable && page.monitors.length > 0
            unavailableReason: page.iccReason !== "" ? page.iccReason
                               : qsTr("Colour profiles need the colormgr package, which is missing")

            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.iccDraftProfile
                options: page.iccProfileOptions()
                onChosen: function (v) { page.iccDraftProfile = String(v); }
            }
        }

        SetRow {
            title: qsTr("Apply ICC")
            sub: qsTr("System default switches it off · a profile is applied again at sign-in")
            available: page.iccAvailable && page.monitors.length > 0
            unavailableReason: page.iccReason !== "" ? page.iccReason
                               : qsTr("Colour profiles need the colormgr package, which is missing")

            SetButton {
                text: qsTr("Apply profile")
                primary: page.iccDirty()
                tone: page.tone
                enabled: page.defaultIccOutput() !== ""
                onClicked: page.saveIccDraft()
            }
        }
    }

    // ══ ORIENTATION & ADAPTIVE SYNC ════════════════════════════════════
    // Both taken from the parallel implementation on
    // `worktree-master-settings`, which carried them where this page did not.
    SetCard {
        // labelled by what it holds: with no screen answering, only Adaptive sync is here
        heading: page.monitors.length > 0 ? qsTr("Orientation and sync") : qsTr("Sync")
        tone: page.tone
        note: qsTr("A rotation asks you to keep or undo it, just like a resolution change, in case the screen becomes unreadable.")

        Repeater {
            model: page.monitors

            delegate: SetRow {
                id: rot
                required property var modelData
                icon: "refresh"
                title: qsTr("Orientation")
                sub: String(modelData.name)

                SetChoice {
                    tone: page.tone
                    // TRK-3511 · a MENU, not four segments. SetChoice renders
                    // segmented while the option count is within
                    // `segmentLimit` (default 4) — and this has exactly four,
                    // so it qualified on COUNT while being far too wide on
                    // TEXT: "Landscape flipped" and "Portrait flipped" put the
                    // segment row past the card's right edge, and because a
                    // SetRow lays title and control on one line, the row drew
                    // ITS OWN LABEL UNDERNEATH the segments — "WAYLAND-1"
                    // legible through the "Landscape" pill at the shipped
                    // 960 px window width.
                    //
                    // The limit is a count, and the constraint here is width,
                    // so the count is the wrong lever; `segmentLimit: 0` is
                    // this component's existing spelling of "always a menu"
                    // (SetPageKeyboard.qml:113 uses it for the same reason —
                    // its list is too long to sit in a row).
                    segmentLimit: 0
                    value: String(page.transformOf(rot.modelData))
                    options: [
                        { value: "0", label: qsTr("Landscape") },
                        { value: "1", label: qsTr("Portrait") },
                        { value: "2", label: qsTr("Landscape flipped") },
                        { value: "3", label: qsTr("Portrait flipped") }
                    ]
                    onChosen: function (v) {
                        page.applySpec(rot.modelData,
                            page.spec(rot.modelData,
                                      rot.modelData.width + "x" + rot.modelData.height,
                                      Number(rot.modelData.refreshRate).toFixed(2),
                                      rot.modelData.scale, v));
                    }
                }
            }
        }

        SetRow {
            icon: "display"
            title: qsTr("Adaptive sync")
            sub: qsTr("Smoother in games · if the desktop flickers, use Fullscreen only")

            SetChoice {
                key: "display_vrr"
                defaultValue: "0"
                tone: page.tone
                segmentLimit: 0     // the value pill: three segments left the caption no room
                options: [
                    { value: "0", label: qsTr("Off") },
                    { value: "1", label: qsTr("On") },
                    { value: "2", label: qsTr("Fullscreen only") }
                ]
                // TRK-3455: no onChosen and no local Process any more. The
                // one-shot hyprctl here made this a write-only key — nothing
                // re-applied it at login, so the page showed the stored
                // choice over a compositor sitting on its default. The store
                // write is enough: HyprApply carries `misc:vrr` in its batch
                // now, applied on every commit and at startup, one writer
                // and one applier like every other session keyword.
            }
        }
    }

    // ══ ARRANGEMENT ════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Arrange displays")
        tone: page.tone
        // one screen has nothing to arrange (the canvas showed a lone tile)
        visible: page.probed && page.monitors.length > 1
        note: qsTr("Drag a screen to where it stands on your desk; screens snap together. Nothing changes until you apply, and a layout you cannot use goes back by itself after 15 seconds.")

        // display-stage-1212: the screens drawn as they stand on the desk (SetDisplayStage): snap, dock, lit shared
        // edges, the arrangement in plain words. The staged layout and its maths stay on this page.
        SetDisplayStage {
            Layout.fillWidth: true
            Layout.margins: Theme.s4
            Layout.preferredHeight: implicitHeight
            host: page
            monitors: page.monitors
            picked: page.arrangePicked
            onPick: function (name) { page.arrangePicked = name; }
        }

        SetRow {
            icon: "display"      // "output" picked the speaker
            title: qsTr("Selected output")
            sub: page.pickedMonitor() ? qsTr("Placed at %1 · click or drag a screen, then apply").arg(page.draftLabel().replace("×", ", "))
                                      : qsTr("Click or drag a screen, then apply the layout")

            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.arrangePicked
                options: page.monitorOptions()
                onChosen: function (v) { page.arrangePicked = String(v); }
            }
        }

        // Apply and Reset are rows of their own, shown while there is a change to apply (they were
        // two buttons in one row, both greyed while the draft matched the screens)
        SetRow {
            icon: "grid"         // "layout" picked the keyboard
            title: qsTr("Layout")
            sub: page.layoutProblem(page.arrangeDraft) === "gap" ? qsTr("The screens must touch before this can be applied")
               : page.layoutProblem(page.arrangeDraft) === "overlap" ? qsTr("Two screens are on top of each other")
               : page.arrangementDirty()
                 ? qsTr("Ready to apply · you can undo it for 15 seconds")
                 : qsTr("Matches the current layout")

            SetButton {
                visible: page.layoutProblem(page.arrangeDraft) !== ""
                width: visible ? implicitWidth : 0
                text: qsTr("Join the screens")
                tone: page.tone
                onClicked: page.dockAll()
            }

            SetButton {
                visible: page.arrangementDirty() && page.layoutProblem(page.arrangeDraft) === ""
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Apply layout")
                tone: page.tone
                enabled: !actor.running
                busy: actor.running && page.pendingMonitor === qsTr("display layout")
                onClicked: page.applyArrangement()
            }
        }
        SetRow {
            visible: page.arrangementDirty()
            icon: "undo"
            title: qsTr("Start over")
            sub: qsTr("Puts the screens back where they are now")
            SetButton {
                text: qsTr("Reset")
                second: true
                tone: page.tone
                onClicked: page.resetArrangement()
            }
        }
    }

    // ══ MIRRORING ══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Mirror displays")
        tone: page.tone
        visible: page.probed
        note: qsTr("Show one screen on another. Like resolution changes, it can be undone for fifteen seconds.")

        SetIceFace {
            visible: page.monitors.length < 2
            compact: true
            kicker: qsTr("MIRROR")
            reading: qsTr("Needs two")
            caption: qsTr("Connect a second screen to mirror")
        }

        SetRow {
            icon: "layers"
            title: qsTr("Mirror screen")
            sub: page.pickedMirrorMonitor()
                 ? qsTr("Shows a copy of another · now %1").arg(page.modeLabel(page.pickedMirrorMonitor()))
                 : qsTr("The screen that shows a copy of another")
            available: page.monitors.length >= 2
            unavailableReason: qsTr("Needs a second display connected")

            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.mirrorPicked
                options: page.monitorOptions()
                onChosen: function (v) {
                    page.mirrorPicked = String(v);
                    var m = page.pickedMirrorMonitor();
                    page.mirrorDraftSource = m ? page.mirrorOf(m) : "";
                }
            }
        }

        SetRow {
            icon: "display"
            title: qsTr("Show")
            sub: page.mirrorDetail()
            available: page.monitors.length >= 2
            unavailableReason: qsTr("Needs a second display connected")

            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.mirrorDraftSource
                options: page.mirrorSourceOptions(page.mirrorPicked)
                onChosen: function (v) { page.mirrorDraftSource = String(v); }
            }
        }

        SetRow {
            icon: "layers"
            title: qsTr("Mirror")
            sub: page.mirrorDirty()
                 ? qsTr("Ready to apply · you can undo it for 15 seconds")
                 : qsTr("Matches the current mirroring")
            available: page.monitors.length >= 2
            unavailableReason: qsTr("Needs a second display connected")

            SetButton {
                visible: page.mirrorDirty()
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Apply mirror")
                tone: page.tone
                enabled: !actor.running
                busy: actor.running && page.pendingMonitor === qsTr("display mirror")
                onClicked: page.applyMirror()
            }
        }
        SetRow {
            visible: page.monitors.length >= 2 && page.mirrorDirty()
            icon: "undo"
            title: qsTr("Start over")
            sub: qsTr("Keeps the mirroring as it is now")
            SetButton {
                text: qsTr("Reset")
                second: true
                tone: page.tone
                onClicked: page.resetMirrorDraft()
            }
        }
    }

    property bool hasSunset: false

    Process {
        id: probeSunset
        running: false
        command: ["sh", "-c",
            "command -v wlsunset >/dev/null 2>&1 && echo yes || echo no"]
        stdout: StdioCollector {
            onStreamFinished: page.hasSunset = String(this.text).trim() === "yes"
        }
    }

    Process {
        id: probeIcc
        running: false
        command: ["env", page.execPath, "nyxus-icc-profile", "status"]
        stdout: StdioCollector {
            onStreamFinished: page.iccAvailable = String(this.text).trim() === "ok"
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    page.iccReason = m.replace(/^nyxus-icc-profile:\s*/, "");
            }
        }
    }

    Process {
        id: probeIccProfiles
        running: false
        command: ["env", page.execPath, "nyxus-icc-profile", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var rows = JSON.parse(String(this.text));
                    page.iccProfiles = Array.isArray(rows) ? rows : [];
                } catch (e) {
                    page.iccProfiles = [];
                    page.iccReason = "could not read ICC profile list: " + e;
                }
            }
        }
        onExited: function (code) { page.problem(code, qsTr("Could not list colour profiles.")); }
    }

    // ── backlight (TRK-980) ─────────────────────────────────────────────
    // `nyxus-brightness probe` answers once, when the page opens: stdout is
    // "<device> <max> <current%>" when a usable backlight exists, exit 2 and
    // a stderr sentence when it does not. The sentence becomes the row's
    // unavailable reason, so the page shows the helper's finding rather
    // than a guess of its own.
    property bool hasBacklight: false
    property string backlightDevice: ""
    property string backlightReason: ""

    Process {
        id: probeBacklight
        running: false
        command: ["env", page.execPath, "nyxus-brightness", "probe"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                var parts = String(this.text).trim().split(/\s+/);
                if (parts.length >= 2 && parts[0] !== "") {
                    page.backlightDevice = parts[0];
                    page.hasBacklight = true;
                    // TRK-3460: the probe's third field is the CURRENT
                    // percent, and this page used to throw it away — the
                    // slider showed the stored key over whatever the
                    // hardware (or the flyout) had actually set, every time
                    // the page opened after anything else moved the light.
                    // Record the truth so the slider opens on it. Guarded so
                    // an unchanged value does not dirty settings.json.
                    if (parts.length >= 3) {
                        var cur = Math.round(Number(parts[2]));
                        if (isFinite(cur) && cur >= 5 && cur <= 100
                            && cur !== SettingsStore.numberValue("display_brightness", 80))
                            SettingsStore.setValue("display_brightness", cur);
                    }
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                // Keep the LAST line — the verdict — not the per-device
                // "refusing …" notes above it. No onExited here: qmllint
                // cannot resolve its ExitStatus parameter and this file must
                // not gain a warning (TRK-980 acceptance 4); a probe that
                // prints no device leaves hasBacklight false, which is the
                // same verdict an exit code would give.
                var lines = m.split("\n").filter(function (l) { return l.trim() !== ""; });
                if (lines.length > 0 && !page.hasBacklight)
                    page.backlightReason = lines[lines.length - 1]
                        .replace(/^nyxus-brightness:\s*/, "");
            }
        }
    }

    Process {
        id: bright
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                // device / max / requested / applied / readback — the helper
                // writes this every time; forwarding it puts the device name
                // in the shell log, which is what TRK-980 lacked.
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Display: brightness — " + m);
            }
        }
        onExited: function (code) { page.problem(code, qsTr("Could not change the brightness.")); }
    }

    // The night-light Process that stood here moved to HyprApply with the
    // command it ran (TRK-3966). Leaving an unused Process behind would be a
    // second, silent way to start a wlsunset.

    // ── Night Light, on the one backend that ships ──────────────────────
    // wlsunset is the only night-light tool in packages.x86_64. Owner
    // 2026-08-19: it has to WARM; do not add a second pill; wire QML to
    // this compositor path rather than handing the schedule to GTK.
    //
    // Always-on used to be expressed as sunrise 00:00 / sunset 23:59 with
    // equal high and low kelvin. That is a 23-hour DAY, and wlsunset may
    // reject high==low — either way the screen stays cold (WIP-685).
    // Until-sign-out is a one-minute DAY at 00:00 and NIGHT for the rest,
    // so the low temperature is what you see. High is low+100 so the pair
    // cannot be rejected. Evenings are sunrise 06:00 / sunset 20:00 with
    // day 6500 K and night at the warmth slider.
    //
    // `exec wlsunset … &` so the Process can exit without killing gamma
    // when you leave this page. pkill first so the flyout pill and this
    // switch cannot stack two wlsunsets.
    // ── audit-0908 · TRK-3966 · this used to BE the backend ─────────────
    // The wlsunset command that was written out here (and again, verbatim, in
    // SidePanel.qml) now lives in `HyprApply`, beside `display_vrr`, for the
    // reason TRK-3455 moved that one: a setting applied only by the handler
    // that changed it is re-applied by nothing at login. The switch said ON
    // over a cold screen after every reboot.
    //
    // The argument is dropped deliberately. `SetSwitch` and the side panel's
    // pill both write the store BEFORE they call this, so `on` was always the
    // value already in `display_nightlight` — a second channel for the same
    // fact, and the kind of duplicate that eventually disagrees. HyprApply
    // reads the store, which is the one source. The parameter is still
    // accepted so the existing call sites read the same, and ignored.
    function applyNight(on) {
        HyprApply.applyNight();
    }

    // TRK-3426: the "Living desktop" and "deep-space view" cards moved to
    // Background (SetPageBackground.qml). They are wallpaper-engine
    // settings — this page's own blurb disclaimed them ("Living wallpaper
    // ships off") and every one of their controls gates on the sky picked
    // over there. Display keeps a link so the old path still lands.
    // settings-hub-1211: what the screen says about itself (Windows: Advanced display). Read-only, from the compositor.
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed && page.instMon !== null; visible: active; asynchronous: true
        sourceComponent: SetCard {
            readonly property var m: page.instMon || ({})
            heading: qsTr("About this display")
            SetRow { icon: "display"; title: qsTr("Panel"); sub: qsTr("Maker and model, as the screen reports them"); valueText: String((m.make || "") + " " + (m.model || "")).trim() !== "" ? String((m.make || "") + " " + (m.model || "")).trim() : qsTr("Not reported") }
            SetRow { available: page.inches(m) > 0; icon: "win"; title: qsTr("Physical size"); sub: qsTr("%1 × %2 mm").arg(m.physicalWidth).arg(m.physicalHeight); valueText: qsTr("%1 inch").arg(page.inches(m).toFixed(1)) }
            SetRow { icon: "drop"; title: qsTr("Colour"); sub: m.colorManagementPreset ? qsTr("Managed as %1").arg(String(m.colorManagementPreset).toUpperCase()) : qsTr("No colour profile in use"); valueText: /2101010/.test(String(m.currentFormat)) ? qsTr("10-bit") : /8888/.test(String(m.currentFormat)) ? qsTr("8-bit") : String(m.currentFormat || "") }
            SetRow { icon: "refresh"; title: qsTr("Adaptive sync right now"); sub: qsTr("The screen waits for each frame instead of the other way round"); valueText: m.vrr ? qsTr("Active") : qsTr("Not active") }
            SetRow { icon: "list"; title: qsTr("Modes it offers"); sub: (m.availableModes || []).slice(0, 4).map(function (x) { return String(x).replace(/x/, " × ").replace(/@([\d.]+)Hz/, function (a, b) { return " at " + Math.round(Number(b)) + " Hz"; }); }).join(" · "); valueText: String((m.availableModes || []).length) }
        }
    }

    // ── GRAPHICS QUALITY (other-machines-1212) ──────────────────────────
    // `bin/nyxus-hwtier` looks at the graphics, the processor and the memory (read-only, no password, a sleeping
    // card stays asleep) and says which tier suits them. A new account gets that tier at its first start; here it
    // can be changed, and Theme § QUALITY TIERS applies it at once. The page only words the tool's answer.
    property var hw: null
    function tierName(t) { return t === "light" ? qsTr("Light") : t === "balanced" ? qsTr("Balanced") : qsTr("Full"); }
    // the part that holds the suggestion down, in words (its `code`); "" when everything allows Full
    function tierWhy() {
        if (!page.hw || page.hw.tier === "full") return qsTr("Graphics, processor and memory all allow it");
        var part = page.hw.reasons.filter(function (r) { return r.allows === page.hw.tier; })[0];
        var words = {
            gpu_none: qsTr("No graphics card was found"),
            gpu_virtual: qsTr("This is a virtual machine"),
            gpu_no_driver: qsTr("The graphics card has no driver loaded"),
            gpu_software: qsTr("The processor is doing the graphics work"),
            gpu_legacy: qsTr("The graphics card only has an older driver"),
            gpu_old_gl: qsTr("The graphics are an older generation"),
            gpu_old: qsTr("The graphics are an older generation"),
            gpu_vram: qsTr("The graphics card has little memory of its own"),
            gpu_builtin: qsTr("The built-in graphics are small or a few years old"),
            gpu_pixels: qsTr("The screens have a lot of pixels for built-in graphics"),
            cpu_few: qsTr("The processor can do few things at once"),
            cpu_old: qsTr("The processor is an early or low-power model"),
            cpu_small: qsTr("The processor has few cores"),
            ram_low: qsTr("There is little memory"),
            ram_mid: qsTr("There is a moderate amount of memory")
        };
        return (part && words[part.code]) || qsTr("Part of the hardware could not be recognised");
    }
    Process {
        id: hwProbe
        running: true
        command: ["python3", "-I", Quickshell.shellPath("bin/nyxus-hwtier"), "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { page.hw = JSON.parse(String(this.text)); }
                catch (e) { page.hw = null; }
            }
        }
        onExited: function (code) { page.problem(code, qsTr("Could not read the graphics hardware.")); }
    }

    SetCard {
        heading: qsTr("Graphics quality")
        tone: page.tone
        note: qsTr("A lower setting draws the moving parts less often, so a slower computer stays quick. The look stays the same.")

        SetRow {
            icon: "display"
            title: qsTr("Quality")
            sub: Prefs.qualityTier === "light" ? qsTr("Still stars, calmer and softer bar fog")
               : Prefs.qualityTier === "balanced" ? qsTr("Stars and bar fog move at about half the rate")
               : qsTr("Everything at its full rate")
            SetChoice {
                key: "quality_tier"
                defaultValue: "full"
                tone: page.tone
                options: [
                    { value: "full",     label: page.tierName("full") },
                    { value: "balanced", label: page.tierName("balanced") },
                    { value: "light",    label: page.tierName("light") }
                ]
            }
        }
        SetRow {
            available: page.hw !== null
            icon: "refresh"
            title: qsTr("Suggested for this computer")
            sub: page.tierWhy()
            valueText: page.hw ? page.tierName(page.hw.tier) : ""
            chip: page.hw && page.hw.tier === Prefs.qualityTier ? qsTr("In use") : ""
        }
        SetRow {
            available: page.hw !== null && page.hw.graphics !== null
            icon: "win"
            title: qsTr("Draws the desktop")
            sub: page.hw ? String(page.hw.processor.name) + (page.hw.memory.gib ? " · " + qsTr("%1 GB of memory").arg(page.hw.memory.gib) : "") : ""
            valueText: page.hw && page.hw.graphics ? String((page.hw.gl && page.hw.gl.renderer.replace(/\s*\(.*$/, "")) || page.hw.graphics.name || page.hw.graphics.vendor) : ""
        }
        SetRow {
            available: page.hw !== null && !page.hw.minimum.ok
            icon: "warn"
            title: qsTr("Below what Nyxus needs")
            sub: page.hw ? page.hw.minimum.missing.map(function (x) {
                     return x.code === "memory" ? qsTr("It needs 8 GB of memory and has %1").arg(x.have)
                          : x.code === "opengl" ? qsTr("Its graphics driver is too old (%1, needs %2)").arg(x.have).arg(x.need)
                          : qsTr("It needs a graphics card with a loaded driver"); }).join(" · ") : ""
        }
    }

    SetCard {
        heading: qsTr("Wallpaper")
        tone: page.tone
        note: qsTr("Starlight, Layers and your picture are all chosen on Wallpaper.")

        SetRow {
            icon: "img"          // the wallpaper glyph (the sky took the globe of Time & language)
            title: qsTr("Desktop sky")
            sub: qsTr("Starlight, Layers, or a picture")
            navigates: true
            onActivated: Bus.openSettings("wallpaper")
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("Other settings for connecting and using devices.")

        SetRow {
            title: qsTr("Wi-Fi")
            sub: qsTr("Scan, join and forget networks")
            navigates: true
            onActivated: Bus.openSettings("network")
        }
        SetRow {
            title: qsTr("Bluetooth")
            sub: qsTr("Pair headphones, speakers and other devices")
            navigates: true
            onActivated: Bus.openSettings("bluetooth")
        }
        SetRow {
            title: qsTr("Sound")
            sub: qsTr("Choose where sound plays")
            navigates: true
            onActivated: Bus.openSettings("sound")
        }
        SetRow {
            title: qsTr("Printers & scanners")
            sub: qsTr("Add a printer and see what is printing")
            navigates: true
            onActivated: Bus.openSettings("printers")
        }
    }

    // ── audit-0908 · TRK-3967 ───────────────────────────────────────────
    // This page wrote five keys and had no Reset row, so the only way back
    // from a bad brightness or a wrong warmth was the whole-file reset on
    // Settings ▸ Reset — which also takes the GTK control center's settings
    // with it — or hand-editing settings.json. `keys` is exactly what the
    // page writes; gate 13r81 fails on a key listed here that the page does
    // not write, and on a key the page writes that is not listed.
    //
    // `quality_tier` is left out on purpose: cleared, it would mean Full, the wrong answer on a slow computer.
    // The card above shows the suggested tier beside the choice instead.
    //
    // Two of these five have a backend that has to be told, and they are told
    // in opposite ways, which is the point of the `cleared` hook:
    //   · display_vrr and the three Night Light keys are re-applied on their
    //     own, because HyprApply runs on every store commit and a clear IS a
    //     commit (TRK-3455 / TRK-3966). Nothing needed here.
    //   · display_brightness has no such applier — the page pushes it to
    //     `nyxus-brightness` on slider release and nowhere else — so without
    //     this handler the row would clear the key and leave the panel at the
    //     brightness the cleared value had set. That is a reset that visibly
    //     does nothing, which is worse than no reset at all.
    // The handler is a named function rather than an inline block because
    // gate 13r81 requires the reset row to be the LAST thing on the page and
    // reads "last" off the braces that follow it. That is a proxy, but it is
    // the gate's proxy, and a page is not the place to argue with it.
    function pushBrightness() {
        page.iccDraftOutput = "";
        page.iccDraftProfile = "";
        if (!page.hasBacklight || bright.running)
            return;
        bright.command = ["env", page.execPath, "nyxus-brightness", "set",
                          String(Math.round(
                              SettingsStore.numberValue("display_brightness", 80)))];
        bright.running = true;
    }

    SetResetRow {
        what: qsTr("Display")
        keys: ["display_brightness", "display_nightlight",
               "display_nightlight_when", "display_nightlight_start",
               "display_nightlight_end", "display_temp", "display_vrr",
               "display_icc_output", "display_icc_profile", "tv_screen"]
        onCleared: page.pushBrightness()
    }
}
