// Nyxus Suxyn — power. THE SUBMERSION.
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
//
// 2026-11-28 · POPUPS-SAFETY. The confirm step is now the menus' own rule, keyed on
// a STRUCTURED flag on the action (`danger: true`, read by MenuModel.needsConfirm -
// never the label): Log out, Restart and Shut down ask once more; Lock, Sleep and
// Hibernate keep the session and act on one press. The armed action is held by its
// ID (`pendingId`), never by its position: Hibernate appearing or vanishing shifts
// every tile after it, and an index would then confirm a DIFFERENT action. The
// second press must be a separate one (MenuModel.confirmStep refuses a press inside
// the double-click interval; a held Enter's repeats are dropped), the question
// times out after MenuModel.confirmMs(), and moving the keyboard or the pointer off
// the armed tile ends it. The armed tile is drawn in Theme.dangerMi, not in an
// inviting accent. An unavailable Hibernate is HIDDEN, tile and sentence (owner
// rule, LAYOUT_GRAMMAR 9c: no disabled rows); `now` still re-checks on its own.
// The tile glyphs are the house OUTLINE set through SetGlyph (9b one family, no
// fills), not the Font Awesome solids they were.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "MenuModel.js" as MenuModel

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

    // Actions. `danger: true` = it ends the session or changes power state, so it
    // asks once more (MenuModel.needsConfirm: the structured flag, not the label).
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
        //   1. THE ENGINE. `nyxus-lock-guard --now` is what BOTH keybinds, the
        //      lid and every other Lock button run. The guard PREFERS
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
        // AND NOT THE SIGNAL ALONE (audit B2, 2026-12-21). Between those two
        // this tile only asked logind to lock, which is a message and not a
        // lock: hypridle is the one that hears it, so with hypridle dead the
        // button did nothing at all. `--now` still asks that way first, for
        // the chime and the weather, then checks, and locks by itself if the
        // session is not locked 1.5 s later.
        //
        // NOT sh -c. A plain argv needs no shell, and `||` was the only reason
        // one was ever spawned here.
        { id: "lock",     label: qsTr("Lock"),      icon: "lock",
          cmd: ["nyxus-lock-guard", "--now"] },
        // locks first, then sleeps: the one command every Sleep in the menus runs
        { id: "sleep",    label: qsTr("Sleep"),     icon: "moon",
          cmd: Sys.sleepCmd },
        // TRK-1301 / TRK-1600, superseded 2026-11-28 by the owner's "no disabled
        // rows" rule (LAYOUT_GRAMMAR 9c): when hibernate is not possible on this
        // box the tile is HIDDEN, with no sentence under the deck (it used to be
        // a greyed tile + a reason). It appears as soon as the probe says yes.
        // `now` re-checks and refuses on stderr, so a race between the probe and
        // the click cannot black-screen.
        // The snowflake / freeze mark: house "hibernate" = the six-arm flake (NOT "snow", which is the
        // weather cloud with flakes). Was Font Awesome \uf2dc, before that \uf0f3 fa-bell.
        // danger: true (popups-safety, decided for the owner 2026-11-28): hibernate is a POWER CHANGE -
        // it saves the session to disk and powers the machine off, and loses the session if resume
        // fails - so it is dangerous by the rule (lock and sleep are the only power rows that are not)
        // and asks once more, exactly like Log out / Restart / Shut down. This also closes the reflow
        // hazard where a confirming press on Log out lands on a Hibernate tile that has just appeared:
        // that press now only arms Hibernate instead of running it. Hibernate is still HIDDEN when the
        // probe says it is unavailable.
        { id: "hibernate", label: qsTr("Hibernate"), icon: "hibernate", danger: true,
          cmd: ["nyxus-hibernate", "now"] },
        // Phase 10: Log out goes through HyprCompat (see run()): a raw `hyprctl dispatch exit` is the 0.56 form
        // and does nothing in the 0.57 Lua session, where the dispatcher is `hl.dsp.exit()`. `cmd` stays the
        // 0.56 form for readers and tests; run() swaps in HyprCompat.dispatchArgv("exit") at press time.
        // 2026-12-04 (sess-logout-confirm): Log out / Restart / Shut down open the ONE session-end flow
        // (SessionEnd.qml), whose confirm card IS the question (60 s countdown, Esc = Cancel), so the tile
        // acts on one press: `confirm: false, why: "asks-itself"` (reviewed: tools/menu-confirm-allow.txt).
        // `cmd` is the old direct action, kept for readers and as Bus.sessionEndDirectArgv's twin.
        { id: "logout",   label: qsTr("Log out"),   icon: "logout", danger: true, confirm: false, why: "asks-itself",
          cmd: ["hyprctl", "dispatch", "exit"] },
        { id: "restart",  label: qsTr("Restart"),   icon: "refresh", danger: true, confirm: false, why: "asks-itself",
          cmd: ["systemctl", "reboot"] },
        { id: "shutdown", label: qsTr("Shut down"), icon: "power", danger: true, confirm: false, why: "asks-itself",
          cmd: ["systemctl", "poweroff"] },
        // Q-036: only on screen while updates are waiting or a restart is owed (UpdateWatch.pendingAny).
        // They install first (nyxus-update --yes) and only then take the normal Restart / Shut down flow.
        { id: "updrestart",  label: qsTr("Update and restart"),   icon: "refresh", danger: true, confirm: false, why: "asks-itself",
          cmd: [] },
        { id: "updshutdown", label: qsTr("Update and shut down"), icon: "power",   danger: true, confirm: false, why: "asks-itself",
          cmd: [] },
        // Phase 10: Windows' Shift+Restart. Shift+click Restart (or Shift+R) restarts straight into the
        // computer's UEFI firmware settings. No tile of its own: it rides the Restart tile, and it is only
        // offered on an EFI machine (fwOk). Asks twice like Restart.
        { id: "firmware", label: qsTr("Restart to firmware settings"), icon: "refresh", danger: true, hidden: true,
          confirm: false, why: "asks-itself",
          cmd: ["systemctl", "reboot", "--firmware-setup"] }
    ]
    // The keyboard letters of every OS shutdown dialog (Phase 10). Same press as a click: a danger
    // action arms on the first press and runs on a second one.
    readonly property var accel: ({ "L": "lock", "S": "sleep", "H": "hibernate", "O": "logout", "R": "restart", "U": "shutdown", "A": "updrestart", "W": "updshutdown" })
    // "L LOCK · S SLEEP · …" for the tiles on screen, in their order
    readonly property string accelLine: {
        var out = [];
        for (var i = 0; i < root.shown.length; i++)
            for (var k in root.accel)
                if (root.accel[k] === root.shown[i].id) out.push(k + " " + String(root.shown[i].label).toUpperCase());
        return out.join(" · ");
    }
    property bool fwOk: false
    Process {
        id: fwProbe
        running: false
        command: ["sh", "-c", "[ -d /sys/firmware/efi ] && echo yes || echo no"]
        stdout: StdioCollector { onStreamFinished: root.fwOk = String(this.text).trim() === "yes" }
    }

    // What is on screen: every action but an unavailable Hibernate (hidden, not grey).
    readonly property var shown: root.actions.filter(function (a) {
        return !a.hidden && (a.id !== "hibernate" || root.hibAvailable)
            && ((a.id !== "updrestart" && a.id !== "updshutdown") || UpdateWatch.pendingAny);
    })
    function actionById(id) {
        for (var i = 0; i < root.actions.length; i++)
            if (root.actions[i].id === id)
                return root.actions[i];
        return null;
    }
    function shownIndex(id) {
        for (var i = 0; i < root.shown.length; i++)
            if (root.shown[i].id === id)
                return i;
        return -1;
    }

    // ── the armed action: held by ID, never by position ─────────────
    property string pendingId: ""     // the action waiting for its second press, "" = none
    property real pendingAt: 0        // time of the last press on it (ms)
    readonly property var pendingAction: root.actionById(root.pendingId)
    Timer {
        id: armT
        interval: MenuModel.confirmMs()
        onTriggered: root.disarm()
    }
    function disarm() {
        armT.stop();
        root.pendingId = "";
        root.pendingAt = 0;
    }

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
    property bool _hibGotOut: false
    property bool _hibGotExit: false
    property bool _hibValidJson: false
    property int _hibExitCode: 0

    function _hibCheckDone() {
        if (!root._hibGotOut || !root._hibGotExit)
            return;
        // nyxus-hibernate --check --json exits 1 by design when hibernate is
        // not configured while still printing valid JSON; only warn on genuine
        // probe failures (unexpected exit code or missing/invalid JSON output).
        if (root._hibExitCode !== 0 && !(root._hibExitCode === 1 && root._hibValidJson))
            console.warn("[PowerMenu] hibernate probe exited code " + root._hibExitCode);
    }

    Process {
        id: hibProbe
        running: false
        command: ["sh", "-c",
            'if command -v nyxus-hibernate >/dev/null 2>&1; then '
          + '  nyxus-hibernate --check --json 2>/dev/null; '
          + 'else echo __NOHIB__; fi']
        onRunningChanged: {
            if (hibProbe.running) {
                root._hibGotOut = false;
                root._hibGotExit = false;
                root._hibValidJson = false;
                root._hibExitCode = 0;
            }
        }
        onExited: function (code) {
            root._hibExitCode = code;
            root._hibGotExit = true;
            root._hibCheckDone();
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = String(this.text).trim();
                root.hibProbed = true;
                root._hibValidJson = false;
                if (raw === "" || raw === "__NOHIB__") {
                    root.hibAvailable = false;
                    root.hibReason = qsTr("nyxus-hibernate is not installed on this system.");
                    root._hibGotOut = true;
                    root._hibCheckDone();
                    return;
                }
                var v = null;
                try {
                    v = JSON.parse(raw);
                } catch (e) {
                    root.hibAvailable = false;
                    root.hibReason = qsTr("hibernate could not be checked — the check returned something unreadable.");
                    root._hibGotOut = true;
                    root._hibCheckDone();
                    return;
                }
                root._hibValidJson = (v !== null && typeof v === "object" && !Array.isArray(v));
                root.hibAvailable = root._hibValidJson && v.available === true;
                // install_reason is the installer's own sentence and is the
                // more actionable of the two; the live reason is the fallback.
                var why = root._hibValidJson ? String(v.install_reason || "").trim() : "";
                if (why === "" && root._hibValidJson)
                    why = String(v.reason || "").trim();
                root.hibReason = root.hibAvailable ? "" : why;
                root._hibGotOut = true;
                root._hibCheckDone();
            }
        }
    }

    // Ice for rest chrome. glacier[0] is the hover rim, never a fill. An ARMED
    // action (Log out / Restart / Shut down asked once) is Theme.dangerMi - the
    // menus' danger colour - in both looks; it used to be magma (an inviting
    // primary, and a Magma colour on Glacier). Bar swirls stay the user's pick.
    readonly property color iceInteractive: Theme.litState[0]
    readonly property color icePrimary:     Theme.litState[5]
    readonly property color iceHairline:    Theme.seamInk

    // T-0295: a backup, a restore or an update that is running is named as soon as the menu is open. Log out, Restart and
    // Shut down then ask about it in the session-end card (SessionEnd.qml: Wait, Stop it, or go anyway), which also knows
    // the jobs that this shell did not start. Only if that flow is not there does the menu ask by itself: a second press.
    readonly property var longJobs: UpdateWatch.activeJobs
    readonly property string jobsLine: root.longJobs.length === 0 ? ""
        : qsTr("Running now: %1").arg(root.longJobs.map(function (j) { return String((j.meta || {}).title || qsTr("Working")); }).join(" · "))
    readonly property var sessionEnds: ["logout", "restart", "shutdown", "firmware"]

    // One press on the action `id`. A danger action arms on its first press and runs on a
    // second, SEPARATE press (MenuModel.confirmStep); anything else runs at once.
    function run(id) {
        var a = root.actionById(id);
        // Not on screen (an unavailable Hibernate) = nothing to run. The CLI
        // would refuse anyway (`now` re-checks).
        if (!a || (root.shownIndex(a.id) < 0 && !(a.id === "firmware" && root.fwOk)))
            return;
        if (!Bus.sessionEndAlive && root.longJobs.length > 0 && root.sessionEnds.indexOf(a.id) >= 0)
            a = Object.assign({}, a, { confirm: true });
        if (MenuModel.needsConfirm(a)) {
            var r = MenuModel.confirmStep(root.pendingId, root.pendingAt, a.id, Date.now(), MenuModel.dblMs(Qt.styleHints));
            if (r.verdict !== "act") {
                root.pendingId = r.key;
                root.pendingAt = r.at;
                armT.restart();
                return;
            }
        }
        root.disarm();
        Bus.powerOpen = false;
        // Audit G1 (2026-12-02) + sess-logout-confirm (2026-12-04): the actions that END the session go
        // through the one flow (SessionEnd.qml): confirm card with a countdown, inhibitors, then every open
        // app is asked to close and waited for, like Windows' "these apps are preventing shutdown". Lock,
        // Sleep and Hibernate keep the session and its apps, so they still run at once.
        if (a.id === "updrestart" || a.id === "updshutdown") {
            UpdateWatch.updateThenEnd(a.id === "updrestart" ? "restart" : "shutdown");
            return;
        }
        if (a.id === "logout" || a.id === "restart" || a.id === "shutdown" || a.id === "firmware") {
            Bus.requestSessionEnd(a.id);
            return;
        }
        Quickshell.execDetached(a.cmd);
    }

    onVisibleChanged: {
        if (!visible) {
            root.disarm();
            return;
        }
        root.kbId = "lock";
        if (!hibProbe.running)
            hibProbe.running = true;
        if (!fwProbe.running)
            fwProbe.running = true;
    }

    // ── the submersion ───────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.90)
        opacity: Bus.powerOpen ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                id: dim
                duration: Bus.powerOpen ? Theme.durRise : Theme.durSink
                easing.type: Easing.Bezier
                easing.bezierCurve: Bus.powerOpen ? Theme.curveRise : Theme.curveSink
            }
        }
    }

    // Click-off and Escape both cancel. A power menu you cannot back out of is
    // the same trap in a different shape.
    MouseArea {
        anchors.fill: parent
        onClicked: Bus.powerOpen = false
    }
    // Keyboard: arrows / Tab move a visible highlight across the tiles,
    // Enter or Space does the highlighted one (the same confirm step the
    // mouse gets), Escape cancels a pending confirmation first and closes
    // second, as the "ESC TO CANCEL" line promises. The highlight is held by
    // action ID too, so a tile appearing does not move it onto another action.
    property string kbId: "lock"
    // moving the highlight off the armed tile (keys or pointer) ends the question
    onKbIdChanged: if (root.pendingId !== "" && root.pendingId !== root.kbId
                       && !(root.pendingId === "firmware" && root.kbId === "restart")) root.disarm()
    onShownChanged: if (root.shownIndex(root.kbId) < 0) root.kbId = "lock"
    function kbStep(dir) {
        var n = root.shown.length;
        if (n === 0)
            return;
        var i = root.shownIndex(root.kbId);
        i = i < 0 ? 0 : (i + dir + n) % n;
        root.kbId = root.shown[i].id;
    }
    function escapeStep() {
        if (root.pendingId !== "")
            root.disarm();
        else
            Bus.powerOpen = false;
    }
    // Enter / Return / Space. A held key's repeats are dropped: a held Enter must
    // never answer the question its first press asked.
    function keyRun(event) {
        event.accepted = true;
        if (event.isAutoRepeat)
            return;
        root.run(root.kbId);
    }
    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: root.escapeStep()
        Keys.onLeftPressed: root.kbStep(-1)
        Keys.onRightPressed: root.kbStep(1)
        Keys.onTabPressed: root.kbStep(1)
        Keys.onBacktabPressed: root.kbStep(-1)
        Keys.onReturnPressed: function (event) { root.keyRun(event); }
        Keys.onEnterPressed: function (event) { root.keyRun(event); }
        Keys.onSpacePressed: function (event) { root.keyRun(event); }
        Keys.onPressed: function (event) {
            var letter = String(event.text || "").toUpperCase();
            if (!event.isAutoRepeat && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                    && root.accel[letter] !== undefined) {
                var id = root.accel[letter];
                if (id === "restart" && (event.modifiers & Qt.ShiftModifier) && root.fwOk) id = "firmware";
                if (root.shownIndex(id) >= 0 || id === "firmware") {
                    root.kbId = id === "firmware" ? "restart" : id;
                    root.run(id);
                }
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Home && root.shown.length) {
                root.kbId = root.shown[0].id;
                event.accepted = true;
            } else if (event.key === Qt.Key_End && root.shown.length) {
                root.kbId = root.shown[root.shown.length - 1].id;
                event.accepted = true;
            }
        }
    }

    // The horizon, raised. Everything below is positioned against `sea`, so
    // the whole ceremony is literally the taskbar's seam brought up to eye
    // level and the actions resting on it.
    Item {
        id: sea
        anchors { left: parent.left; right: parent.right }
        y: parent.height * (Bus.powerOpen ? 0.52 : 1.0)
        height: 1
        opacity: Bus.powerOpen ? 1 : 0

        Behavior on y {
            NumberAnimation {
                duration: Bus.powerOpen ? Theme.durCeremony : Theme.durSink
                easing.type: Easing.Bezier
                easing.bezierCurve: Bus.powerOpen ? Theme.curveRise : Theme.curveSink
            }
        }
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }

        // The living paint, in the risen seam. Same component, same rules:
        // brightest at the line, dying out above and below it. Loaded on
        // demand — see Flyout.qml: a ShaderEffectSource in a never-exposed
        // window segfaults the scene graph.
        Loader {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            height: 150
            active: Prefs.swirlEnabled && Bus.powerOpen
            sourceComponent: Swirl {
                // ── TRK-3720 · MATCH THE BOTTOM BAR ──────────────────────
                // Owner: "swirl color needs to match the bottom bar swirls".
                //
                // The ramp was NEVER the difference — this Swirl inherits the
                // same `PaintMood.ramp` array BarSeam passes explicitly. What
                // differed is the branch of `swirl_view.frag` the display pass
                // returns from, chosen by `paintMode`:
                //
                //   "shadow-bar" -> OCCLUDER branch. Pure black paint read by
                //                   what it HIDES of a faint neutral glow, two
                //                   thin lit contours, alpha 0 (added light).
                //   "paint"      -> COLOUR branch. Bloom, wet sheen, filmic
                //                   shoulder, saturation lift, alpha to 0.88
                //                   (it covers).
                //
                // The display constants below fork on the same switch because
                // BarSeam forks its own on `occluder` — putting both surfaces
                // on one branch with different calibration would look no more
                // matched than before. Values are BarSeam's occluder column.
                //
                // ONE WORD TO REVERSE. This surface has been reversed three
                // times; the fourth should cost `matchBar: false`, which
                // restores exactly the colour treatment he praised.
                //
                // TRK-4177 · false now, owner request. The reference moved
                // again: he wants every surface to wear the START MENU's
                // swirls, and Start runs the colour branch. `matchBar: false`
                // is that branch, and it is the very treatment this comment
                // has been holding armed — "match the bar" and "match Start"
                // now coincide, because the bar itself has left the occluder
                // branch to follow the same ruling (see BarSeam TRK-4177).
                property bool matchBar: false

                // The off-branch mirrors Start's own paintMode expression so
                // MAGMA forces the colour branch there too, rather than
                // depending on `Prefs.swirlMode` staying "paint".
                paintMode: matchBar ? "shadow-bar" : (Theme.lookMagma ? "paint" : Prefs.swirlMode)
                // one-surface-1212 (owner 12-12: "the old yellowish colour on some pop-ups"): under the black-from-the-glass look this
                // strip takes the BAR's own swirl tokens (BarSeam: Theme.sbMono ramp, white contour), so it matches the bottom bar's
                // swirls again as the owner asked. It was still running the warm paint ramp (an orange streak behind the menu).
                ramp: Theme.mxBleed ? Theme.sbMono(PaintMood.ramp) : PaintMood.ramp
                contourColor: Theme.mxBleed ? Theme.sbWhite : Theme.icePrime
                contourTintAmount: 0.85
                intensity: Prefs.swirlIntensity
                cornerRadius: Theme.r0
                interactive: false
                playIntroOnLoad: true
                introStrength: 0.75
                // swirl-live.html's `pill` preset, same reasoning as Flyout.qml.
                // The sweep stays full here — the power menu is centred, so
                // there is no "this end of the screen" to slice it to.
                curlAmp: 0.64
                force: 4400
                decayRate: 0.30
                simShort: 80
                // TRK-3669 · 1.75 -> 1.15. The owner's note on the first ice
                // render was that it read NEON rather than matte, and the ramp
                // was not the cause: swapping the bright stop for its
                // half-saturation twin moved rendered saturation 0.62 -> 0.63,
                // i.e. not at all. The DISPLAY stage was amplifying it. This
                // surface sat at 1.75 while Launcher runs 0.92 with the note
                // "headroom, so cores hold structure", Spill 1.06 and BarSeam
                // 1.30 — the power menu was the loudest paint-mode surface in
                // the build by a wide margin. 1.15 puts it between Spill and
                // BarSeam and leaves the solver's structure intact.
                exposure: (Theme.mxBleed ? 0.22 : 1.0) * (matchBar ? 1.30 : 1.15)      // the bar's own factors under the look (BarSeam)
                sheen: Theme.mxBleed ? 0.0 : 0.35
                bloom: Theme.mxBleed ? 0.4 : 1.0
                // TRK-3669 · 0.9 -> 0.62. Exposure fixed the STRUCTURE (the
                // solver's turbulence is visible again instead of a blown white
                // band) but the sweep's ends still read hot. Opacity is the
                // right lever for that and exposure is not: dropping exposure
                // again would flatten the detail that was just recovered,
                // whereas opacity sits the whole sweep BACK behind the tiles
                // without touching what it is made of.
                opacity: 0.62
                audioBass: Beat.bass
                audioMid: Beat.mid
                audioHigh: Beat.high
                audioPulse: Beat.pulse
                musicActive: Beat.hot
            }
        }

        // The resting hairline, so the ceremony reads even with paint off.
        Repeater {
            model: [
                { h: 2,  a: 0.80 },
                { h: 7,  a: 0.14 }
            ]
            delegate: Rectangle {
                id: hair
                required property var modelData
                // T-0218: on the black glass the horizon is the Board's wine line, a hairline with no light round it
                readonly property color endInk: Theme.mxBleed ? Theme.wineLine : root.iceHairline
                readonly property color midInk: Theme.mxBleed ? Theme.wineGraph : root.icePrimary
                visible: !Theme.mxBleed || hair.modelData.h === 2
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                height: hair.modelData.h
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.00; color: "transparent" }
                    GradientStop { position: 0.18; color: Theme.soften(hair.endInk, hair.modelData.a) }
                    GradientStop { position: 0.50; color: Theme.soften(hair.midInk, hair.modelData.a) }
                    GradientStop { position: 0.82; color: Theme.soften(hair.endInk, hair.modelData.a) }
                    GradientStop { position: 1.00; color: "transparent" }
                }
            }
        }
    }

    // ── the question, above the line ─────────────────────────────────
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: deck.top
        anchors.bottomMargin: Theme.s10
        spacing: Theme.s5
        opacity: Bus.powerOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }

        // T-0218: the name of what is asked, told like a card's name, with the Board's line running out on both sides of it
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            BoardRule { id: ruleL; width: Theme.mxBleed ? 120 : 0; y: Math.round((parent.height - height) / 2); transform: Scale { origin.x: ruleL.width / 2; xScale: -1 } }
            Text {
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: root.pendingAction ? root.pendingAction.label.toUpperCase() : qsTr("POWER")
                font.family: Theme.fUi
                font.pixelSize: Theme.mxBleed ? Theme.tLabel : Theme.tMicro
                font.weight: Theme.mxBleed ? Font.DemiBold : Font.Medium
                font.letterSpacing: Theme.mxBleed ? Theme.trackLabel : Theme.trackMicro * 2
                color: Theme.mxBleed ? (root.pendingAction ? Theme.swDanger : Theme.swaTextSoft) : root.pendingAction ? Theme.dangerMi : Theme.swLabel
            }
            BoardRule { width: Theme.mxBleed ? 120 : 0; y: Math.round((parent.height - height) / 2) }
        }
        // The question, never cut off: a fixed width that WRAPS (no elide), so
        // "Shut down? Press again to confirm." reads whole in any language.
        Text {
            renderType: Theme.textCrisp
            anchors.horizontalCenter: parent.horizontalCenter
            width: 520
            elide: Text.ElideNone
            textFormat: Text.PlainText
            text: root.pendingAction
                  ? qsTr("%1? Press again to confirm.").arg(root.pendingAction.label) + "\n"
                    + (root.sessionEnds.indexOf(root.pendingId) >= 0 ? qsTr("What is running now would be cut off.") : qsTr("Your session is saved to disk."))
                  : qsTr("What would you like to do?")
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tTitle
            font.weight: Font.Light
            font.letterSpacing: Theme.trackTitle
            color: Theme.swText
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }
        Text {
            renderType: Theme.textCrisp
            anchors.horizontalCenter: parent.horizontalCenter
            width: 520
            visible: text !== ""
            textFormat: Text.PlainText
            text: root.jobsLine
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            color: Theme.swWarn
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }
    }

    // ── the actions, resting on the line ─────────────────────────────
    Row {
        id: deck
        anchors.horizontalCenter: parent.horizontalCenter
        y: sea.y - height + Theme.s2
        spacing: Theme.s6
        opacity: Bus.powerOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }

        Repeater {
            // settings-freeze-1212: matched by id, so "Update and restart / shut down" coming or going makes those two, not all of them
            model: ScriptModel { values: root.shown; objectProp: "id" }
            delegate: Item {
                id: act
                required property var modelData
                required property int index
                width: 116
                height: 116
                clip: true
                transformOrigin: Item.Center
                scale: tap.pressed ? 0.97
                     : (act.armed ? 1.06
                        : (hov.hovered ? 1.04 : 1.0))
                Behavior on scale {
                    NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
                }

                readonly property string aid: act.modelData.id
                readonly property bool kbOn: root.kbId === act.aid && Bus.powerOpen
                readonly property bool armed: root.pendingId === act.aid || (act.aid === "restart" && root.pendingId === "firmware")
                readonly property bool dimmed: root.pendingId !== "" && !act.armed
                readonly property bool restIce:
                    act.modelData.id === "lock" || act.modelData.id === "sleep"
                // armed = asked once (only a danger action can be): the danger state
                readonly property color tone: Theme.mxBleed ? Theme.mbW : act.armed ? Theme.dangerMi : root.icePrimary
                readonly property real fade: act.dimmed ? 0.30 : 1.0
                readonly property string pipKind: (!act.armed && act.restIce && hov.hovered) ? "ice" : "off"

                // The keyboard highlight: a ring round the tile.
                Rectangle {
                    anchors.fill: parent
                    anchors.bottomMargin: Theme.s5
                    z: 40
                    radius: Theme.r2
                    color: "transparent"
                    border.width: Theme.mxBleed ? 1.5 : 2
                    border.color: Theme.mxBleed ? (act.armed ? Theme.swDanger : Theme.mbW) : act.armed ? Theme.dangerMi : Theme.weave     // copper weave: the active tile ring is warm
                    visible: act.kbOn
                }

                // corners-1212: ONE radius for everything in the tile (the shadow and the floor were r3 under an r2
                // pane), and no outer glow: the tile is clipped to its own square, so the pane's 34 px bloom and the
                // shadow's pale glow were both cut into a lighter square plate behind the rounded tile.
                DeepShadow { anchors.fill: parent; anchors.bottomMargin: Theme.s5; radius: Theme.r2 }
                SeptPane {
                    bloomAtRest: !Theme.mxBleed
                    // Direction A floor mode "token" (owner-approved option a): every
                    // FLOATING surface sits on the one floor token. This surface had none,
                    // so app windows read straight through it.
                    SurfaceFloor { cornerRadius: Theme.r2 }

                    anchors.fill: parent
                    anchors.bottomMargin: Theme.s5
                    elevation: 3
                    radius: Theme.r2
                    opacity: act.fade
                    Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                    // TRK-3370 — the widgets' stack (opaque elevated floor as
                    // the Pane fill, panelMid + swellGround below), replacing
                    // the glassFill wash: the tiles now stand on the same
                    // slab as every widget. Hover is a wash OVER the stack.
                    fill: Theme.elevated
                    // ROSE: the tile is a plate. Power, restart and log out are the copper ramp (heat and power);
                    // lock and sleep are the rose one
                    RimLight { mx: Theme.mx; visible: Theme.rose && !Theme.mxBleed; z: 6; anchors.fill: parent; radius: Theme.r2; spill: 0; body: false        // the tile keeps its layered glass; this is the light on it
                        heat: !act.restIce; hot: hov.hovered || act.kbOn || act.armed; pressed: tap.pressed; rimRest: act.restIce ? Theme.rimRest : 0.62 }
                    focusLevel: tap.pressed ? 1.0 : (hov.hovered || act.armed ? 1.0 : 0.35)

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: Theme.panelMid
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r2
                        gradient: Gradient {
                            GradientStop { position: 0.00; color: Theme.swellGroundTop }
                            GradientStop { position: 0.50; color: Theme.swellGroundMid }
                            GradientStop { position: 1.00; color: Theme.swellGroundFoot }
                        }
                    }
                    // T-0218: the Board's wine line round the tile, on the one black glass (the plate of pool wine that lay on it
                    // is gone). Under the pointer or the keyboard the line lifts; the armed action has the failing tone
                    BoardFrame { z: 5; anchors.fill: parent; radius: Theme.r2; pool: false; lit: hov.hovered || tap.pressed || act.kbOn; level: act.armed ? 2 : 0 }
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r2
                        opacity: Theme.rose || Theme.mxBleed ? 0 : 1
                        // Qt.color: paintLayers holds hex STRINGS and soften() reads .r/.g/.b (GAPS D-1), so the
                        // hover wash was a black 10 % instead of the pale glacier one it was written to be.
                        color: Theme.soften(Qt.color(Theme.litLook[5]), 0.10)
                        visible: (hov.hovered || tap.pressed) && !act.armed
                    }
                    // armed: the tile is washed in the danger colour (a warning, not an invitation)
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: Theme.soften(Theme.dangerMi, Theme.aWash)
                        visible: act.armed && !Theme.mxBleed
                    }

                    SeptGlassEdge {
                        rich: Theme.glassRich      // T-0218: nothing of its own lies under the edge now, so the tile is the same layered glass as every sheet
                        anchors.fill: parent
                        radiusTL: Theme.r2
                        radiusTR: Theme.r2
                        radiusBR: Theme.r2
                        radiusBL: Theme.r2
                        // TRK-3629 · quieted with the Start menu and the side panel.
                        // `edging` scales the Lip and the Sheen — the layers the owner
                        // saw stacked on the Start menu's edge on 2026-09-01. This
                        // surface had never set it either, so it took the 1.0 default
                        // while SidePanel ran 0.85, the widget chips 0.70/0.85, SetSlab
                        // 0.46/0.66 and Toasts 0.35. 0.85 is SidePanel's value: the same
                        // rung every other floating pane that was actually tuned uses.
                        // Nothing else moves — body stays 0, the swell, ReactiveEdge and
                        // the seam are untouched.
                        edging: 0.85
                        // Deliberately NO body (WIP-259). These five tiles are
                        // the one floating surface whose backdrop this shell
                        // controls: the power menu dims the entire screen
                        // behind itself first, so there is no window left to
                        // read through — the condition every other Swell has
                        // to solve does not exist here. They already carry
                        // glassFill / glassFillStrong, which on a 90%-dimmed
                        // screen is a slab. Adding a body would make them the
                        // black rectangles the comment above says they must
                        // not be.
                        body: 0
                        wash: 0
                    }
                    // The mirror rim — Launcher.qml § the mirror rim carries
                    // the ruling (2026-08-14, "complete … system wide").
                    // Card weight, SetCard's own numbers.
                    SeptMirrorEdge {
                        visible: !Theme.mxBleed      // T-0218: the wine line is the tile's one outline
                        radiusTL: Theme.r2; radiusTR: Theme.r2
                        radiusBR: Theme.r2; radiusBL: Theme.r2
                        depth: 12
                        strength: 0.62
                    }
                    // 1 px glacier[4] seam (widget chips). glacier[0] is the
                    // hover rim, never a fill. Theme.dangerMi only while armed.
                    Loader { active: (!Theme.rose || act.armed) && !Theme.mxBleed; visible: active; z: 7; anchors.fill: parent
                        sourceComponent: SeptCutRect {
                            radius: Theme.r2
                            color: "transparent"
                            borderWidth: 1
                            borderColor: act.armed
                                ? Theme.dangerMi
                                : Theme.soften(hov.hovered || tap.pressed
                                               ? Theme.weave            // copper weave: the hover rim is warm
                                               : root.iceHairline,
                                               hov.hovered || tap.pressed ? 0.85 : 0.45)
                            Behavior on borderColor { ColorAnimation { duration: Theme.durQuick } }
                        } }

                    Loader { active: !Theme.rose && act.pipKind !== "off"; visible: active; anchors.right: parent.right; anchors.top: parent.top; anchors.rightMargin: Theme.s3; anchors.topMargin: Theme.s3; z: 8
                        sourceComponent: StatusPip { mx: Theme.mx

                            tip: true
                            kind: act.pipKind
                            pulse: false
                        } }

                    Column {
                        z: 8
                        anchors.centerIn: parent
                        width: parent.width - Theme.s5 * 2
                        spacing: Theme.s4

                        // the house outline glyph, ring-less (iconSmallMax = the largest glyph-alone tier)
                        SetGlyph { mx: Theme.mx
                            anchors.horizontalCenter: parent.horizontalCenter
                            name: act.modelData.icon
                            size: Theme.iconSmallMax
                            color: Theme.mxBleed ? Theme.mbW : act.armed ? Theme.dangerMi
                                 : (hov.hovered || tap.pressed
                                    ? (Theme.rose ? (act.restIce ? Theme.roseWhite : Theme.weaveGlow) : root.icePrimary)
                                    : Theme.swBody)
                        }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width
                            textFormat: Text.PlainText
                            text: act.modelData.label
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap      // Q-036: "Update and shut down" is two lines, not "Update and s..."
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            clip: true
                            color: Theme.mxBleed ? (hov.hovered || tap.pressed || act.armed ? Theme.mbW : Theme.mbT1) : hov.hovered || tap.pressed || act.armed ? Theme.swText : Theme.swBody
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                        }
                    }
                }

                // Its root in the risen seam — the same language as an app's
                // root in the Row. The danger colour when the action is armed.
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: act.height - 3
                    height: 3
                    radius: 1.5
                    width: act.armed ? 74 : (hov.hovered || tap.pressed ? 46 : 0)
                    color: Theme.mxBleed ? Theme.mbW : Theme.rose && !act.armed ? (act.restIce ? Theme.rosePink : Theme.weaveGlow) : act.tone
                    opacity: act.fade
                    Behavior on width {
                        NumberAnimation {
                            duration: Theme.durBase
                            easing.type: Easing.Bezier
                            easing.bezierCurve: Theme.curveMove
                        }
                    }
                }

                HoverHandler {
                    id: hov
                    cursorShape: Qt.PointingHandCursor
                    // onto a tile: the highlight follows (and leaves any OTHER armed tile, which
                    // disarms it); off the armed tile: the question ends
                    onHoveredChanged: {
                        if (hovered)
                            root.kbId = act.aid;
                        else if (act.armed)
                            root.disarm();
                    }
                }
                TapHandler {
                    id: tap
                    onTapped: function (ep) {
                        root.run(act.aid === "restart" && (ep.modifiers & Qt.ShiftModifier) && root.fwOk ? "firmware" : act.aid);
                    }
                }
            }
        }
    }

    Text {
        renderType: Theme.textCrisp
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: sea.bottom
        anchors.topMargin: 118
        text: root.pendingId !== "" ? qsTr("ESC TO CANCEL")
            : root.accelLine + (root.fwOk ? qsTr(" · SHIFT+R FIRMWARE") : "") + qsTr("  ·  ESC OR CLICK ANYWHERE TO CLOSE")
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        font.weight: Font.Medium
        font.letterSpacing: Theme.trackMicro
        color: Theme.swLabel
        opacity: Bus.powerOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
    }
}
