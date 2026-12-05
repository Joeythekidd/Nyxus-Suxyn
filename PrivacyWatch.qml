pragma Singleton
pragma ComponentBehavior: Bound
// Nyxus Suxyn — who is using the microphone, the camera or the screen, right now.
// sec-indicators (Q-032, 2026-12-04; decision #10: a small pill top-right, macOS-style).
//
// Three sources, all EVENT-DRIVEN (the shell never polls for this):
//   MICROPHONE  PipeWire capture streams (media.class Stream/Input/Audio) from the
//               live Pipewire model. A stream that records a SPEAKER's monitor (the
//               bar's music visualiser, a screen recorder taking system sound) is not
//               the microphone: it is skipped when PipeWire marks it
//               stream.capture.sink, or when every link into it comes from a sink.
//   CAMERA      privacy-watch.py (inotify on /dev/video*, then /proc/*/fd) for apps
//               that open the camera directly, plus PipeWire video capture streams
//               (Stream/Input/Video) for apps that use it through PipeWire / the portal.
//               When the only holder is PipeWire itself, the stream's app is the name.
//   SCREEN      a portal screen share (xdg-desktop-portal-hyprland's "xdph-streaming"
//               node in PipeWire: browsers, OBS, calls) and Nyxus's own recorder
//               (RecordWatch). A program that captures the screen without the portal
//               and is not Nyxus's recorder is not seen; the privacy page says so.
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick

Singleton {
    id: pw

    // A stream node's properties (application.name, media.class, stream.capture.sink) are only
    // filled in once the node is BOUND: an unbound PwNode carries its name and type flags only
    // (seen in the fence 2026-12-04: keys empty, type 13). So every stream node is tracked (there
    // are a handful: the apps playing or recording right now), and until its properties arrive the
    // type flags decide: Audio|Stream|Sink = an app recording sound; Video|Stream|Sink = an app
    // taking a picture.
    readonly property var streamNodes: {
        var out = [];
        var all = Pipewire.nodes ? Pipewire.nodes.values : [];
        for (var i = 0; i < all.length; ++i)
            if (all[i] && all[i].isStream) out.push(all[i]);
        return out;
    }
    PwObjectTracker { objects: pw.streamNodes }

    // ── microphone ──────────────────────────────────────────────────────
    function _cls(n) {
        var c = (n && n.properties) ? String(n.properties["media.class"] || "") : "";
        if (c !== "" || !n) return c;
        var ty = Number(n.type);
        if (ty === Number(PwNodeType.AudioInStream)) return "Stream/Input/Audio";
        if ((ty & Number(PwNodeType.Video)) && (ty & Number(PwNodeType.Stream)) && (ty & Number(PwNodeType.Sink)))
            return "Stream/Input/Video";
        return "";
    }
    function _label(n) {
        if (!n) return "";
        var p = n.properties || ({});
        var s = p["application.name"] || p["application.process.binary"] || n.description || n.nickname || n.name;
        return String(s || qsTr("An app"));
    }
    // nyxus-permguard's stand-in (Q-032 fix round 1): a silent capture stream, linked to nothing, that
    // clears a mute WirePlumber remembered for an app switched back on. Hidden only while it has no link:
    // anything copying the marker and actually listening still shows.
    function _standin(n) {
        var p = n.properties || ({});
        if (String(p["nyxus.permguard.release"] || "") !== "true")
            return false;
        var groups = Pipewire.linkGroups ? Pipewire.linkGroups.values : [];
        for (var i = 0; i < groups.length; ++i)
            if (groups[i] && groups[i].target === n) return false;
        return true;
    }
    function _fromSinkOnly(n) {

        var p = n.properties || ({});
        if (String(p["stream.capture.sink"] || "") === "true")
            return true;
        var groups = Pipewire.linkGroups ? Pipewire.linkGroups.values : [];
        var any = false, allSinks = true;
        for (var i = 0; i < groups.length; ++i) {
            var g = groups[i];
            if (!g || g.target !== n || !g.source)
                continue;
            any = true;
            if (!g.source.isSink)
                allSinks = false;
        }
        return any && allSinks;
    }

    readonly property var micApps: {
        var out = [], seen = {};
        var all = pw.streamNodes;
        for (var i = 0; i < all.length; ++i) {
            var n = all[i];
            if (pw._cls(n) !== "Stream/Input/Audio" || pw._fromSinkOnly(n) || pw._standin(n))
                continue;
            var l = pw._label(n);
            if (seen[l]) continue;
            seen[l] = true;
            out.push({ app: l, id: n.id, blocked: pw._denied("mic", n) });
        }
        return out;
    }
    // true while at least one app is really hearing the microphone (not one switched off in
    // Settings > App permissions, which nyxus-permguard keeps muted: it records silence)
    readonly property bool micLive: {
        for (var i = 0; i < pw.micApps.length; ++i)
            if (!pw.micApps[i].blocked) return true;
        return false;
    }

    // ── the owner's App permissions choices (nyxus-permguard's file; read only here) ──
    // Matched like the guard matches: the program, the app name, its app id, case ignored.
    readonly property string permPath: (Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "") + "/.config"))
        + "/nyxus/app-permissions.json"
    property var perm: ({})
    FileView {
        id: permFile
        path: pw.permPath
        watchChanges: true
        printErrors: false
        onFileChanged: permFile.reload()
        onLoaded: {
            try { pw.perm = JSON.parse(permFile.text()) || ({}); }
            catch (e) { pw.perm = ({}); }
        }
        onLoadFailed: pw.perm = ({})
    }
    function _denied(kind, n) {
        var d = ((pw.perm || {})[kind] || {}).deny || [];
        if (!d.length || !n) return false;
        var p = n.properties || ({});
        var ids = [p["application.process.binary"], p["application.name"], p["application.id"],
                   p["pipewire.access.portal.app_id"], p["flatpak.app-id"]];
        for (var i = 0; i < ids.length; ++i) {
            if (!ids[i]) continue;
            var v = String(ids[i]).toLowerCase();
            for (var j = 0; j < d.length; ++j)
                if (String(d[j]).toLowerCase() === v) return true;
        }
        return false;
    }

    // ── screen ──────────────────────────────────────────────────────────
    readonly property var screenApps: {
        var out = [];
        var all = Pipewire.nodes ? Pipewire.nodes.values : [];
        for (var i = 0; i < all.length; ++i) {
            var n = all[i];
            var nm = String((n && n.name) || "");
            if (nm.indexOf("xdph-streaming") === 0 || nm.indexOf("xdpw-stream") === 0)
                out.push({ app: qsTr("Through the share picker"), id: n.id });
        }
        if (RecordWatch.active)
            out.push({ app: qsTr("Screen recording (Nyxus)"), id: -1 });
        return out;
    }

    // ── camera ──────────────────────────────────────────────────────────
    property var camHolders: []          // from privacy-watch.py
    property var camDevices: []
    property bool camWatchOk: false
    readonly property var camApps: {
        var out = [], seen = {};
        var pwHeld = false;
        for (var i = 0; i < pw.camHolders.length; ++i) {
            var h = pw.camHolders[i];
            var a = String(h.app || "");
            if (a === "pipewire" || a === "wireplumber") { pwHeld = true; continue; }
            var label = a !== "" ? a : qsTr("An app of another user");
            if (seen[label]) continue;
            seen[label] = true;
            out.push({ app: label, id: h.pid || 0 });
        }
        var all = pw.streamNodes;
        for (var j = 0; j < all.length; ++j) {
            var n = all[j];
            if (pw._cls(n) !== "Stream/Input/Video") continue;
            var l = pw._label(n);
            if (seen[l]) continue;
            seen[l] = true;
            out.push({ app: l, id: n.id });
        }
        // PipeWire holds the device but no app stream is visible (a portal client of
        // another user, or the stream is still connecting): still in use, say so.
        if (pwHeld && out.length === 0)
            out.push({ app: qsTr("An app through PipeWire"), id: 0 });
        return out;
    }

    readonly property bool mic: pw.micApps.length > 0
    readonly property bool camera: pw.camApps.length > 0
    readonly property bool screen: pw.screenApps.length > 0
    readonly property bool any: pw.mic || pw.camera || pw.screen

    // The camera watcher runs for the whole session (a blocked read on inotify: no CPU).
    // A crash restarts it after a pause, never in a tight loop.
    Process {
        id: camProc
        running: true
        command: ["setpriv", "--pdeathsig", "TERM", "python3", "-I", "-u", Quickshell.shellPath("privacy-watch.py")]
        stdout: SplitParser {
            onRead: function (line) {
                try {
                    var st = JSON.parse(String(line));
                    pw.camHolders = st.camera || [];
                    pw.camDevices = st.devices || [];
                    pw.camWatchOk = true;
                } catch (e) {
                    console.warn("[PrivacyWatch] bad line from privacy-watch.py: " + e);
                }
            }
        }
        stderr: SplitParser { onRead: function (line) { console.warn("[PrivacyWatch] " + line); } }
        onExited: function (code) {
            pw.camWatchOk = false;
            pw.camHolders = [];
            camRestart.restart();
        }
    }
    Timer {
        id: camRestart
        interval: 10000
        repeat: false
        onTriggered: camProc.running = true
    }
}
