// Nyxus Suxyn — LoginCurtain: login → desktop as ONE flow (login-handoff-1212, the owner 12-12).
//
// What he saw: the login picture, a flash of it again on the desktop, a hard switch to his own background, then the
// bar, widgets and icons arriving one after another. Each piece was right; nothing joined them.
//
// How the hand-off works now, in order:
//   1. the greeter fades its card away and ends on its stars + Earth;
//   2. the session's first paint is that SAME picture (`nyxus-login-bridge`, the 12-02 design, kept);
//   3. the moment this shell can draw, it lays that same picture over the whole screen (this file), so nothing
//      appears to change while the sky, the bar and the widgets assemble underneath, unseen;
//   4. when they are up, the picture fades away once and the finished desktop is simply there.
//   login-sky-handoff-1213 (the owner 12-13: the picture stayed on after login, even over a terminal he opened, and then his galaxy
//   appeared): step 4 now also waits for the galaxy itself. Headliner.qml reports `Bus.skyPainted` when it has put its finished
//   frame (stars, glass, layers) on screen; the picture fades away only onto that, never onto a bare sky or onto the login still
//   under it, and it goes as soon as that and the settle/icons rules below are met. Apps built at login (AppSlot warm set) hold
//   their start until then (Bus.loginSkyWait) so the GUI thread is the sky's alone while it comes up.
//
// It only exists in the first seconds of a session: the compositor's own start time is in
// HYPRLAND_INSTANCE_SIGNATURE (<hash>_<epoch>_<n>). A shell restart later in the day never shows it.
//
// SAFETY, because it covers the screen:
//   · it never takes the keyboard and clicks pass straight through it (empty input mask);
//   · `cap` lifts it after Theme.loginCurtainCapMs no matter what the rest of the shell is doing;
//   · a missing or unreadable picture, or the setting `login_curtain` = false, removes it at once;
//   · once lifted the windows are destroyed, not hidden.
// Layer namespace `nyxus-splash`: the compositor already has its rules (fade, no blur) in nyxus-signature.conf.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: cur

    readonly property string still: "/usr/share/nyxus-greeter/stars-earth-still.png"     // the picture the greeter ends on
    readonly property real bornAt: {
        var m = /_(\d{9,11})_/.exec(Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "");
        return m ? Number(m[1]) : 0;
    }
    readonly property bool forced: Quickshell.env("NYXUS_LOGIN_CURTAIN") === "1"        // the test bench: show it without a login

    // decided once, as this is made (not a moment later): the windows below must exist before the bar's do
    property bool up: cur.forced || (cur.bornAt > 0 && (Date.now() / 1000 - cur.bornAt) < Theme.loginCurtainFreshS)
    property bool lifting: false
    // told to the rest of the shell: held = the picture is up and has not begun to lift
    readonly property bool held: cur.up && !cur.lifting
    onHeldChanged: Bus.loginHold = cur.held
    property bool settled: false      // the shell has had its moment to draw after its settings arrived
    property bool iconsSeen: false    // the desktop icons (a separate program) are on screen
    property bool iconsWaited: false

    function lift() { if (cur.up && !cur.lifting) { cur.lifting = true; done.start(); console.info("[LoginCurtain] lift at " + Date.now() + " sky=" + Bus.skyPainted + "/" + Bus.skyWindows + " icons=" + cur.iconsSeen); } }
    function drop() { cur.up = false; }
    // the sky is painted: every Headliner window that exists has put its finished galaxy on screen. No Headliner window at all (another
    // sky_mode, the living wallpaper) = nothing to wait for once the shell has settled (by then the windows are made if there are any).
    readonly property bool skyOk: cur.loaded && (Bus.skyWindows > 0 ? Bus.skyPainted >= Bus.skyWindows : cur.settled)
    function check() { if (cur.settled && cur.skyOk && cur.partsOk && (cur.iconsSeen || cur.iconsWaited)) cur.lift(); }
    // login-speed-1213: the parts loaded after the first build (the widget column) are drawn too
    readonly property bool partsOk: Bus.loginPending <= 0
    onPartsOkChanged: if (cur.partsOk) cur.check()
    // (checked from skyOk's own change: a handler on Bus.skyPainted can run before this binding has been re-evaluated)
    onSkyOkChanged: { console.info("[LoginCurtain] sky ok=" + cur.skyOk + " at " + Date.now()); cur.check(); }
    // told to the rest of the shell: waiting for the sky (see Bus.loginSkyWait)
    readonly property bool skyWait: cur.up && !cur.lifting && !cur.skyOk
    onSkyWaitChanged: Bus.loginSkyWait = cur.skyWait

    // the setting can only be read once the settings have arrived; off = gone at once (the bridge's picture is under it)
    readonly property bool allowed: !SettingsStore.loaded || Prefs.loginCurtain
    onAllowedChanged: if (!cur.allowed) cur.drop()

    readonly property bool loaded: SettingsStore.loaded
    onLoadedChanged: if (cur.loaded && cur.up) { settle.start(); iconsWait.start(); }
    Component.onCompleted: { Bus.loginHold = cur.held; Bus.loginSkyWait = cur.skyWait; console.info("[LoginCurtain] up=" + cur.up + " at " + Date.now()); if (cur.loaded && cur.up) { settle.start(); iconsWait.start(); } }

    Timer { id: settle; interval: Theme.loginCurtainSettleMs; onTriggered: { cur.settled = true; console.info("[LoginCurtain] settled at " + Date.now()); cur.check(); } }
    Timer { id: iconsWait; interval: Theme.loginCurtainIconsMs; onTriggered: { cur.iconsWaited = true; cur.check(); } }
    Timer { id: cap; interval: Theme.loginCurtainCapMs; running: cur.up; onTriggered: cur.lift() }
    Timer { id: done; interval: Theme.durCeremony + 120; onTriggered: cur.drop() }

    // are the desktop icons up yet? They are another program's layer, so ask the compositor, quietly, while we wait.
    Timer {
        interval: 250; repeat: true
        running: cur.up && !cur.lifting && !cur.iconsSeen && cur.loaded
        onTriggered: if (!look.running) look.running = true
    }
    Process {
        id: look
        command: ["hyprctl", "layers"]
        stdout: SplitParser {
            onRead: function (line) { if (String(line).indexOf("namespace: nyxus-desktop") >= 0) { cur.iconsSeen = true; console.info("[LoginCurtain] icons seen at " + Date.now()); cur.check(); } }
        }
    }

    Variants {
        model: cur.up ? Quickshell.screens : []
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            color: "transparent"
            anchors { left: true; right: true; top: true; bottom: true }
            // Ignore, and NO exclusiveZone line: setting a zone at all puts the window back in the mode that keeps clear
            // of the bar's reserved strip, and the picture then sat above the bar with the bar in plain view under it
            // (fence frames int11-curtain c14, c24).
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "nyxus-splash"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}

            Image {
                anchors.fill: parent
                source: "file://" + cur.still
                fillMode: Image.PreserveAspectCrop
                asynchronous: false
                cache: false
                onStatusChanged: if (status === Image.Error) cur.drop()
                opacity: cur.lifting ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.durCeremony; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
            }
        }
    }
}
