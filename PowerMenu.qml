// Nyxus Suxyn — power. REBUILT 2026-11-28 (suxyn lane 4) as a floating card in the family
// (PowerCard.qml: StartSlab glass, rows with glyph plates, inline confirm). The old horizon
// ceremony (rising seam, swirl, 116 px tiles) is gone; the safety notes below still hold.
// THE SUBMERSION (old name).
//
// WHY THIS EXISTS. The Start menu already had a power button, and it ran:
//
//     nyxus-power || wlogout || hyprctl dispatch exit
//
// `nyxus-power` does not exist. `wlogout` is not packaged. So it always fell
// through to the third option, which kills the session instantly — no
// confirmation, no shut down, no restart, no sleep. The owner logged into the
// preview, could not find any way out, and had to hard-reset the machine.
//
// A button that always destroys your session is worse than no button, so this
// is a real menu with a confirm step on anything that loses work. Every action
// goes through systemd/loginctl rather than a helper script, so there is no
// binary to be missing. That contract is unchanged.
//
// WHAT CHANGED (HORIZON §5.5). This is the one ceremony in the system, and the
// only place `durCeremony` is allowed. The desktop darkens and the horizon
// RISES to the middle of the screen — the same seam, the same living paint,
// the same "objects resting on a line" language as the taskbar Row, just
// brought up to eye level. Confirming a destructive action turns the seam gold
// under that action alone.
//
// The point is not decoration. The actions that end your session should feel
// different from every other click in the desktop, which is exactly what a
// confirm step is for; a moment of ceremony is a moment to change your mind.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: root
    // 2026-11-22 (overlay-bug): bounded linger Timer instead of `dim.running`,
    // and the keyboard + input region are released the instant the menu is
    // closed (they used to stay Exclusive / full-screen for the whole fade-out
    // and for as long as a stalled animation kept the surface mapped: a full-
    // screen, keyboard-grabbing, fading-to-invisible surface). Same belt and
    // braces ContextMenu got after its 2026.08.07 incident.
    visible: Bus.powerOpen || lingerT.running
    Timer {
        id: lingerT
        interval: Theme.durSink + 80
    }
    Connections {
        target: Bus
        function onPowerOpenChanged() { if (!Bus.powerOpen) lingerT.restart(); }
    }
    mask: Region {
        width: Bus.powerOpen ? root.width : 0
        height: Bus.powerOpen ? root.height : 0
    }

    anchors { top: true; bottom: true; left: true; right: true }
    // Owner 2026-08-19: optical air above the bar, same s5 as Start. The
    // ceremony still fills the desktop; the bar stays visible underneath.
    margins.bottom: Theme.chromeH + Theme.s5
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    // Needs the keyboard so Escape closes it and so a stray click cannot land
    // on the desktop behind a destructive confirm.
    WlrLayershell.keyboardFocus: Bus.powerOpen ? WlrKeyboardFocus.Exclusive
                                               : WlrKeyboardFocus.None
    WlrLayershell.namespace: "nyxus-power"

    // Actions. `confirm` is true for anything that loses unsaved work.
    readonly property var actions: [
        // ONE LOCK, and it is the Earth one. Owner ruling, 2026-08-31.
        //
        // This tile used to run `sh -c "loginctl lock-session || hyprlock"`,
        // and that `|| hyprlock` was the ONLY route left in the build that can
        // start a bare hyprlock without `nyxus-lock-guard` choosing it \u2014
        // measured: it is the single executable `hyprlock` invocation outside
        // the guard in `shell/`, `etc/skel/` and `nyxus-scripts/` (every other
        // occurrence is a comment, a `neverFrost` pattern or a search keyword).
        //
        // Three things came back with it, and none of them are cosmetic:
        //
        //   1. THE ENGINE. `loginctl lock-session` is what BOTH keybinds run
        //      (`hyprland.conf:639` Super+L and `:776` Super+Ctrl+Alt+L, and
        //      the two committed twins of that file are byte-identical, so
        //      there is no shipped-copy ambiguity here). It reaches hypridle's
        //      `lock_cmd`, which calls `nyxus-lock-guard`, which PREFERS
        //      `shell/Lock.qml` \u2014 the Earth surface \u2014 and falls back to
        //      hyprlock only when the shell fails a live pre-flight. Bare
        //      hyprlock skipped that choice entirely and always drew the wrong
        //      lock, which is exactly the complaint.
        //
        //   2. THE WIP-114 REFUSAL. `nyxus-lock-guard` checks FIRST that the
        //      account can be unlocked and explains instead of locking when it
        //      cannot. Bare hyprlock has no such check, so this tile could
        //      lock a passwordless account into a state whose only exit is a
        //      hard reset \u2014 the owner met that once and photographed it.
        //
        //   3. THE CHIME AND THE WEATHER. `hypridle.conf:69` runs
        //      `nyxus-sound lock` and refreshes `nyxus-lock-weather` on the way
        //      in. The bypass silently dropped both.
        //
        // And TRK-3470 is the reason the removed branch is worth naming: a
        // bare hyprlock that outlived its unlock, with stderr on /dev/null,
        // blocked correct locking for 18+ minutes and cost three rounds of
        // diagnosis. This was a route that could produce one.
        //
        // NOT sh -c. A plain argv needs no shell, and `||` was the only reason
        // one was ever spawned here.
        { id: "lock",     label: qsTr("Lock"),      icon: "lock", sub: qsTr("Lock the screen"), confirm: false,
          cmd: ["loginctl", "lock-session"] },
        { id: "sleep",    label: qsTr("Sleep"),     icon: "sleep", sub: qsTr("Suspend to memory"), confirm: false,
          cmd: ["systemctl", "suspend"] },
        // TRK-1301 / TRK-1600. The tile is ALWAYS here. When hibernate is not
        // possible on this box it is shown disabled with the reason under the
        // deck — the TRK-1305 ruling is "no silent impossibility", so a
        // missing swapfile must read as a sentence a person can act on, never
        // as a tile that quietly is not there. `now` re-checks and refuses on
        // stderr, so a race between the probe and the click cannot black-screen.
        // Glyph was `\uf0f3` (fa-bell); `\uf2dc` is the snowflake / freeze mark.
        { id: "hibernate", label: qsTr("Hibernate"), icon: "hibernate", sub: qsTr("Save to disk and power off"), confirm: false,
          cmd: ["nyxus-hibernate", "now"] },
        { id: "logout",   label: qsTr("Log out"),   icon: "logout", sub: qsTr("End this session"), confirm: true,
          cmd: ["hyprctl", "dispatch", "exit"] },
        { id: "restart",  label: qsTr("Restart"),   icon: "restart", sub: qsTr("Close everything and restart"), confirm: true,
          cmd: ["systemctl", "reboot"] },
        { id: "shutdown", label: qsTr("Shut down"), icon: "shutdown", sub: qsTr("Close everything and power off"), confirm: true,
          cmd: ["systemctl", "poweroff"] }
    ]

    property int pending: -1        // index awaiting confirmation, -1 = none

    // -- hibernate availability (TRK-1301) ----------------------------
    // `nyxus-hibernate --check --json` is the ONE place this question is
    // answered: kernel support, a disk-backed swap >= RAM, resume= on the
    // running command line, logind's own verdict, and the installer's
    // recorded `install_reason` when --setup could not wire it. Re-probed on
    // every open rather than once per session: a swapfile can be laid down,
    // or a kernel updated, while this session is still running.
    property bool hibAvailable: false
    property string hibReason: ""
    property bool hibProbed: false

    Process {
        id: hibProbe
        running: false
        command: ["sh", "-c",
            'if command -v nyxus-hibernate >/dev/null 2>&1; then '
          + '  nyxus-hibernate --check --json 2>/dev/null; '
          + 'else echo __NOHIB__; fi']
        onExited: function (code) { if (code !== 0) console.warn("[PowerMenu] hibernate probe exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = String(this.text).trim();
                root.hibProbed = true;
                if (raw === "" || raw === "__NOHIB__") {
                    root.hibAvailable = false;
                    root.hibReason = qsTr("nyxus-hibernate is not installed on this system.");
                    return;
                }
                var v = null;
                try {
                    v = JSON.parse(raw);
                } catch (e) {
                    root.hibAvailable = false;
                    root.hibReason = qsTr("hibernate could not be checked — the check returned something unreadable.");
                    return;
                }
                root.hibAvailable = v.available === true;
                // install_reason is the installer's own sentence and is the
                // more actionable of the two; the live reason is the fallback.
                var why = String(v.install_reason || "").trim();
                if (why === "")
                    why = String(v.reason || "").trim();
                root.hibReason = root.hibAvailable ? "" : why;
            }
        }
    }

    // Hibernate is shown only when it can work (LAYOUT_GRAMMAR 9c: no disabled rows). The reason
    // it cannot ("no swapfile", "no resume=") is on Settings > Power, which reads the same probe.
    readonly property var shownActions: {
        var o = [];
        for (var i = 0; i < root.actions.length; i++)
            if (!(root.actions[i].id === "hibernate" && !root.hibAvailable)) o.push(root.actions[i]);
        return o;
    }

    onVisibleChanged: {
        if (!visible) return;
        if (!hibProbe.running)
            hibProbe.running = true;
    }

    // dim the desktop; a click outside the card closes (a power menu you cannot back out of is a trap)
    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.62)
        opacity: Bus.powerOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Bus.powerOpen ? Theme.durRise : Theme.durSink; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
    }
    MouseArea { anchors.fill: parent; onClicked: Bus.powerOpen = false }

    PowerCard {
        id: pcard
        anchors.centerIn: parent
        actions: root.shownActions
        shown: Bus.powerOpen
        onRun: function (a) {
            Bus.powerOpen = false;
            Quickshell.execDetached(a.cmd);
        }
        onCloseRequested: Bus.powerOpen = false
    }
}
