pragma Singleton
// Nyxus Suxyn — AwayWatch: is anybody at the machine? ONE answer for the whole shell (Q-002b, 2026-12-04).
//
// It was born inside BorderPulse (Q-002): the window-rim glow stops writing when nobody is there (and, since Q-002
// D1, only when the screensaver will cover the screen by then; that condition is BorderPulse's own). The bar
// fog now pauses on exactly the same rule (owner, decision #28: "after 5 min with no input and no audible
// media the fog freezes on its frame, and carries on the moment you are back"), so the rule moved here and
// both read it. Nothing about the rule changed in the move:
//
//   idle     `ext-idle-notify-v1` through the compositor, 300 s, inhibitors RESPECTED: a playing video
//            (or anything else that took an idle inhibit) keeps `idle` false, so a film is never "away".
//   audible  an MPRIS player is Playing (read here directly, so it does NOT depend on Settings > Follow music),
//            or the beat tap hears a stream (`Beat.enabled && Beat.hot`, which also catches a browser stream
//            with no MPRIS object when Follow music is on). Somebody listening with their hands off the
//            keyboard is there, whatever the Follow music switch says.
//   away     idle && !audible (AwayRule.js, tested by tests/test_away_rule.js).
//
// Any keyboard or pointer input ends `idle` in the same event-loop turn the compositor reports it (the
// `resumed` event), so a reader that follows `away` reacts at once.
//
// ── test hook (fence only) ───────────────────────────────────────────────────────────────────────────────
// NYXUS_AWAY_TEST_SECS=N (set only by the sealed test fence) makes the idle timeout N seconds instead of 300,
// so a run can watch the fog freeze without waiting five minutes, and enables `qs ipc call away testAudible
// true|false`, a stand-in for Beat.hot (the fence has no audio). Without the variable the timeout is 300 and
// testAudible refuses. The idle detection itself is still the real compositor protocol in both cases.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import QtQuick
import "AwayRule.js" as Rule

Singleton {
    id: watch

    readonly property int _testSecs: Math.max(0, parseInt(Quickshell.env("NYXUS_AWAY_TEST_SECS") || "0") || 0)
    readonly property bool testMode: watch._testSecs > 0
    // A constant for the life of the shell: IdleMonitor arms its notification with the timeout it has when it
    // is created and does not re-arm on a later write (Screensaver.qml § the idle source), so this never moves.
    readonly property int timeoutSecs: watch.testMode ? watch._testSecs : 300

    IdleMonitor {
        id: mon
        timeout: watch.timeoutSecs
        respectInhibitors: true
    }

    property bool _testAudible: false
    readonly property bool idle: mon.isIdle
    readonly property bool mprisPlaying: {
        const v = (Mpris.players && Mpris.players.values) ? Mpris.players.values : [];
        for (let i = 0; i < v.length; i++)
            if (v[i] && v[i].isPlaying === true)
                return true;
        return false;
    }
    readonly property bool audible: Rule.audible(Beat.enabled, Beat.hot, watch.mprisPlaying, watch._testAudible)
    readonly property bool away: Rule.away(watch.idle, watch.audible)

    IpcHandler {
        target: "away"
        function state(): string {
            return JSON.stringify({ away: watch.away, idle: watch.idle, audible: watch.audible,
                                    beatEnabled: Beat.enabled, beatHot: Beat.hot, mprisPlaying: watch.mprisPlaying, timeout: watch.timeoutSecs,
                                    testMode: watch.testMode, testAudible: watch._testAudible });
        }
        function testAudible(on: bool): string {
            if (!watch.testMode) return "refused: test hook off";
            watch._testAudible = on;
            return "testAudible=" + on;
        }
    }
}
