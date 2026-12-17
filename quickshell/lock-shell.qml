//@ pragma Env NYXUS_SHELL_ROLE=lock
//@ pragma Env NYXUS_BEAT_OFF=1
// ↑ proc-isolation (2026-12-05, decision #82): this file is the root of a SECOND, separate
// Quickshell instance that does one thing: the lock screen. `//@ pragma Env` is read before Qt
// starts, so every singleton this process loads (Prefs, SettingsStore, MediaSource) can tell it
// is the lock instance and stay passive: it never re-applies the look, never writes settings,
// never seeks the player. The main shell (shell.qml) is untouched by that variable.
// Defense-in-depth: `NYXUS_BEAT_OFF=1` ensures this isolated lock process can never start `Beat`
// / `nyxus-beat-engine` (Beat.qml disables itself via `_alive: Quickshell.env("NYXUS_BEAT_OFF") !== "1"`),
// even if a shared singleton such as Theme references `Beat`.
//
// Nyxus Suxyn — THE LOCK PROCESS.
//
// ── why a separate process ───────────────────────────────────────────────
// Until 12-05 the lock lived inside the main shell (shell.qml → Lock). Under ext-session-lock a
// lock client that DIES leaves the compositor locked with no surface, by protocol design. So any
// crash of the main shell — a QML exception in an app, an OOM kill of a 1 GB process, a GPU reset
// — took the lock surface with it: a dead red/black screen until a TTY rescue. The lock is now its
// own small process, so:
//   · the main shell crashing does nothing to the lock (it is not in that process any more);
//   · the lock process crashing is answered by `nyxus-lock-shell`, its supervisor, which starts it
//     again at once. On start, this process reads the "engaged" marker that only it writes
//     (Lock.qml, under $XDG_RUNTIME_DIR) and, if the session was supposed to be locked, locks again
//     immediately. With Hyprland's `misc:allow_session_lock_restore` (set on this build) a new
//     client takes over a lock whose client died, so the screen is drawn again within ~2 s;
//   · if it cannot come back, the supervisor starts hyprlock over the dead lock (the floor).
//
// ── what is the same ─────────────────────────────────────────────────────
// `Lock.qml` is the very same file: same look, same PAM stack (/etc/pam.d/hyprlock), same IPC
// verbs. `nyxus-lock-guard` is still the ONLY thing that starts a lock and still refuses to lock
// an account with no password (WIP-114). It now asks THIS instance (`qs -p …/lock-shell.qml`)
// instead of the main shell.
//
// ── what the main shell keeps ────────────────────────────────────────────
// `LockState.qml`: a read-only mirror of the marker, so the bar fog, widgets, saver and window
// decorations still stand down while locked, and `qs ipc call lock state` on the main shell still
// answers for nyxus-shell-restart.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: lockRoot
    // Never hot-reload: a reload while locked is exactly the "lockscreen app died" path
    // (2026-11-20). A changed file takes effect at the next start of this process.
    settings.watchFiles: false

    // FIRST child, for the same reload-by-position reason as LOCK057-FIRST in shell.qml.
    Lock { id: nyxLock }

    // ── the idle-lock BACKSTOP (proc-iso-1212) ───────────────────────────
    // The idle lock is started by the main shell (Screensaver.qml, `power.lock_secs`); hypridle has no
    // lock listener on this build. So with the main shell dead, backing off or hung, an idle session
    // was never locked. This process watches the same compositor idle clock and locks 15 s after the
    // main shell should have. Same setting (0 = never), same inhibitors, same one door: the guard,
    // which does nothing when the session is already locked.
    readonly property int idleSecs: Prefs.lockSecs > 0 ? Prefs.lockSecs + 15 : 0
    IdleMonitor {
        id: idleBackstop
        enabled: lockRoot.idleSecs > 0 && idleBackstop.timeout > 0 && !nyxLock.locked && !reArm.running
        timeout: lockRoot.idleSecs
        onTimeoutChanged: reArm.restart()   // ext-idle-notify fixes the timeout at creation: re-create it
        onIsIdleChanged: {
            if (!idleBackstop.isIdle || nyxLock.locked || idleGuard.running)
                return;
            console.info("lock-shell: idle for " + lockRoot.idleSecs + " s and still unlocked (the main shell did not lock) - locking");
            idleGuard.running = true;
        }
    }
    Timer { id: reArm; interval: 1 }
    Process { id: idleGuard; command: ["nyxus-lock-guard"] }

    IpcHandler {
        target: "lock"
        // Every verb returns a distinctive STRING: `qs ipc call` exits 0 even when the target does
        // not exist ("Target not found."), so the guard matches output, never the exit code.
        function ready(): string { return "ready"; }
        function engage(): string { nyxLock.engage(); return "engaged"; }
        // It does NOT unlock (lock-ipc-release-1212). Every program running as this user can make
        // this call, so it used to be a way past the password. The verb stays so that a caller is
        // told where the way back in is. `nyxus-lock-guard --release` asks for the password, and
        // the lock checks it itself (Lock.qml, "the way back in from a console").
        function release(): string {
            if (!nyxLock.locked) return "open";
            console.warn("Lock: an IPC call asked to unlock without a password: refused");
            return "refused: needs the password. On a console (Ctrl+Alt+F2) run: nyxus-lock-guard --release";
        }
        function state(): string { return nyxLock.locked ? "locked" : "open"; }
        // Which instance answered. Lets tests and the guard prove they reached the lock process.
        function role(): string { return "lock-process"; }
    }
}
