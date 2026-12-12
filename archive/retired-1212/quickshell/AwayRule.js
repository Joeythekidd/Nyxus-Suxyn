.pragma library
// AwayRule.js — the "is anybody there" rule, pure (no QML, no I/O). Q-002b, 2026-12-04.
// Read by AwayWatch.qml (the one presence source) and BarSeam.qml (the bar fog's hold). Tested by
// tests/test_away_rule.js with node, the same way BtModel.js is.
//
//   idle     the compositor says there has been no keyboard/mouse input for the timeout (ext-idle-notify,
//            inhibitors respected: a playing video holds one, so a film is never "away")
//   audible  music is playing: an MPRIS player is Playing (independent of Settings > Follow music) or the beat
//            tap hears it (Beat.enabled && Beat.hot)
//   away     idle AND not audible. Somebody listening to music is there, even with their hands off.

function audible(beatEnabled, beatHot, mprisPlaying, testAudible) {
    return (!!beatEnabled && !!beatHot) || !!mprisPlaying || !!testAudible;
}

function away(idle, isAudible) {
    return !!idle && !isAudible;
}

// The bar fog's hold (BarSeam.fogHeld). Every reason but `awayPause` is the bar-fog-perf rule that was
// already there (locked, a true-fullscreen window over the bar, the music view faded it out); `awayPause`
// is the owner's Settings switch (bar_fog_away_pause, default on) and `isAway` is away() above.
function fogHeld(locked, fullscreenOver, musicFaded, awayPause, isAway) {
    return !!locked || !!fullscreenOver || !!musicFaded || (!!awayPause && !!isAway);
}

// Why the fog is held, as one word for `qs ipc call barseam state` and the tests ("" = running).
function heldWhy(locked, fullscreenOver, musicFaded, awayPause, isAway) {
    if (locked) return "locked";
    if (fullscreenOver) return "fullscreen";
    if (musicFaded) return "music";
    if (awayPause && isAway) return "away";
    return "";
}

// Q-002c round 2: one line of `pactl subscribe` -> does it ask the beat tap for a fresh look? The tap's
// answer (which sink, which playback streams, is anything uncorked) can only move when a playback stream
// comes, goes or changes (cork/uncork is a 'change' on its sink-input), or the server changes (a new default
// sink). A sink 'change' is how pipewire-pulse announces mute/unmute and the tap's answer depends on sink
// mute (nyxus-beat-tap.sh), so sink events count. Source, card and client chatter does not. While this stream is alive the tap needs no
// timer to catch the one case no Quickshell event announces (a long-lived stream that un-corks).
function tapEvent(line) {
    var m = /^Event '(new|change|remove)' on (sink-input|sink|server) #/.exec(String(line || "").trim());
    return !!m;
}
