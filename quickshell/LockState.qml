// Nyxus Suxyn — the MAIN shell's view of the lock (proc-isolation, 2026-12-05, decision #82).
//
// The lock screen is no longer in this process: it runs as its own Quickshell instance
// (lock-shell.qml → Lock.qml), supervised by `nyxus-lock-shell`, so a crash of the main shell
// can never take the lock surface with it. This object is what is LEFT here: a read-only mirror
// of the lock process's "engaged" marker ($XDG_RUNTIME_DIR/nyxus-lock-engaged-<display>), so
// everything that stands down under the lock (bar fog, widgets, screensaver, window
// decorations) keeps reading `nyxLock.locked` exactly as before.
//
// It cannot lock or unlock anything. It holds no WlSessionLock and no PAM context, and it never
// writes the marker (one writer: Lock.qml in the lock process).
//
// ⚠ A dead lock process leaves the marker at "1" — and that is RIGHT: the compositor keeps the
// session locked when its lock client dies, so "locked" is still the truth until the restarted
// lock process (or the user, via PAM) says otherwise.
import Quickshell
import Quickshell.Io
import QtQuick

Scope {
    id: lockState

    readonly property bool locked: marker.loadedText === "1"

    readonly property string markerPath: {
        const rd = Quickshell.env("XDG_RUNTIME_DIR") || "";
        const wl = Quickshell.env("WAYLAND_DISPLAY") || "";
        return (rd !== "" && wl !== "") ? rd + "/nyxus-lock-engaged-" + wl : "";
    }

    FileView {
        id: marker
        // The text as last read; "" while the file does not exist (never locked this session).
        property string loadedText: ""
        path: lockState.markerPath
        watchChanges: true
        printErrors: false
        // A tiny file on tmpfs: read synchronously so `locked` is right from the first frame.
        blockLoading: true
        onLoaded: marker.loadedText = String(marker.text()).trim()
        onLoadFailed: marker.loadedText = ""
        onFileChanged: marker.reload()
    }

    // ── the notification feed for the lock screen ────────────────────────
    // The notification SERVER is this process (Sys.qml owns org.freedesktop.Notifications; there
    // must never be two). The lock screen in its own process therefore cannot read
    // `Sys.notifications` — loading Sys there would start a second daemon. So while the session is
    // locked this shell hands the lock process the little it draws (app, summary, body, urgency, ts;
    // see LockNotes.qml) through a file beside the marker:
    //   $XDG_RUNTIME_DIR/nyxus-lock-notes-<display>.json   (0700 runtime dir, tmpfs)
    // Written ONLY while locked, emptied ("[]") at unlock, and it carries nothing the lock screen
    // would not show: nothing at all with `lock_notifications` off, no bodies with
    // `lock_notifications_hide_body` on.
    readonly property string notesPath: {
        const rd = Quickshell.env("XDG_RUNTIME_DIR") || "";
        const wl = Quickshell.env("WAYLAND_DISPLAY") || "";
        return (rd !== "" && wl !== "") ? rd + "/nyxus-lock-notes-" + wl + ".json" : "";
    }
    readonly property bool notesAllowed: SettingsStore.boolValue("lock_notifications", true)
    readonly property bool notesHideBodies: SettingsStore.boolValue("lock_notifications_hide_body", false)
    // The newest 20 in ARRIVAL order (oldest first), exactly the order of Sys.notifications.
    readonly property string notesJson: {
        if (!lockState.locked || !lockState.notesAllowed || !Sys.notifications)
            return "[]";
        const all = Sys.notifications.values;
        if (!all || all.length === 0)
            return "[]";
        // Reference Sys.notifHistory inside the binding so QML tracks updates to arrival timestamps.
        const hist = Sys.notifHistory;
        const out = [];
        for (let i = Math.max(0, all.length - 20); i < all.length; i++) {
            const n = all[i];
            if (!n)
                continue;
            const rawApp = String(n.appName || "");
            const rawSummary = String(n.summary || "");
            let ts = 0;
            if (hist) {
                for (let j = 0; j < hist.length; j++) {
                    const entry = hist[j];
                    if (entry && entry.app === rawApp && entry.summary === rawSummary) {
                        const cand = Number(entry.ts);
                        if (Number.isFinite(cand) && cand > 0)
                            ts = cand;
                        break;
                    }
                }
            }
            out.push({
                "appName": rawApp.substring(0, 40),
                "summary": rawSummary.substring(0, 512),
                "body": lockState.notesHideBodies ? "" : String(n.body || "").substring(0, 2048),
                "urgency": Number(n.urgency) || 0,
                "ts": ts
            });
        }
        return JSON.stringify(out);
    }
    property string _notesWritten: ""
    function _writeNotes(): void {
        if (lockState.notesPath === "" || lockState._notesWritten === lockState.notesJson)
            return;
        // Unlocked with nothing written yet by this process: nothing to clear. (Locked, an
        // empty list IS written: a restarted main shell has a fresh, empty notification list,
        // and the lock must not keep showing the dead process's notifications.)
        if (lockState._notesWritten === "" && lockState.notesJson === "[]" && !lockState.locked)
            return;
        notesFile.setText(lockState.notesJson + "\n");
        lockState._notesWritten = lockState.notesJson;
    }
    onNotesJsonChanged: Qt.callLater(lockState._writeNotes)
    FileView {
        id: notesFile
        path: lockState.notesPath
        atomicWrites: true
        blockWrites: true
        printErrors: false
    }

    // ── nobody is drawing the lock (proc-iso-1212) ───────────────────────
    // nyxus-lock-shell replaces a dead or hung lock process by itself. If the supervisor is gone too
    // (both killed), the session would sit locked with nothing to type into. This shell is a separate
    // process, so it can notice: locked, and the lock's heartbeat has not changed for 30 s. It then runs
    // the guard, which puts a working lock over a dead one and does nothing when a lock is alive (hyprlock
    // writes no heartbeat, so that case comes here too and is a no-op). It never unlocks anything.
    property string _beatSeen: ""
    property int _beatQuiet: 0
    FileView {
        id: beat
        path: lockState.markerPath === "" ? "" : lockState.markerPath.replace("nyxus-lock-engaged-", "nyxus-lock-beat-")
        preload: false
        blockLoading: true
        printErrors: false
    }
    Process { id: recoverGuard; command: ["nyxus-lock-guard"] }
    function _checkBeat(): void {
        if (!lockState.locked) { lockState._beatQuiet = 0; return; }
        beat.reload();
        const b = String(beat.text());
        if (b !== lockState._beatSeen) { lockState._beatSeen = b; lockState._beatQuiet = 0; return; }
        if (++lockState._beatQuiet < 10 || recoverGuard.running)
            return;
        lockState._beatQuiet = 0;
        console.warn("LockState: the session is locked but the lock screen has been silent for 30 s - running nyxus-lock-guard");
        recoverGuard.running = true;
    }

    // Backstop for the watch: the marker is written atomically (a rename), and the very first
    // write creates a file that did not exist when the watch was set up. Either can slip past a
    // file watcher, so the marker is also re-read every few seconds. Re-reading a two-byte file
    // on tmpfs costs nothing; a bar that still thinks it is locked would cost the fog and the
    // widgets until the next change.
    Timer {
        running: lockState.markerPath !== ""
        interval: 3000
        repeat: true
        onTriggered: { marker.reload(); lockState._checkBeat(); }
    }
}
