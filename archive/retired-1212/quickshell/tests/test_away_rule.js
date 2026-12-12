// node tests/test_away_rule.js — AwayRule.js: when the bar fog pauses for "away" (Q-002b, decision #28)
// The rule AwayWatch.qml and BarSeam.qml read, plus a timeline: the owner's evening, minute by minute,
// with the compositor's idle flag modelled as "no input for >= timeout seconds, unless an inhibitor".
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../AwayRule.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0, n = 0;
const eq = (a, b, m) => { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };

// ── audible: Beat.enabled && Beat.hot, or the fence's stand-in ──
eq(ctx.audible(true, true, false, false), true, "beat hears music");
eq(ctx.audible(true, false, false, false), false, "beat on, silent, nothing playing");
eq(ctx.audible(false, true, false, false), false, "Follow music off: the beat tap alone never counts");
eq(ctx.audible(false, false, true, false), true, "Follow music OFF + MPRIS Playing: audible");
eq(ctx.audible(true, false, true, false), true, "Follow music ON + MPRIS Playing: audible");
eq(ctx.audible(true, true, true, false), true, "everything on");
eq(ctx.audible(false, false, false, true), true, "fence stand-in");
eq(ctx.audible(undefined, undefined, undefined, undefined), false, "unset = not audible");

// ── away: idle and not audible ──
eq(ctx.away(false, false), false, "input recently");
eq(ctx.away(true, false), true, "idle, silent");
eq(ctx.away(true, true), false, "idle but music: there");
eq(ctx.away(false, true), false, "typing to music");

// ── the hold: the old three reasons are untouched, away needs the switch ──
for (const L of [false, true]) for (const F of [false, true]) for (const M of [false, true])
    for (const P of [false, true]) for (const A of [false, true]) {
        const want = L || F || M || (P && A);
        eq(ctx.fogHeld(L, F, M, P, A), want, `held L${+L} F${+F} M${+M} P${+P} A${+A}`);
        eq(ctx.heldWhy(L, F, M, P, A) !== "", want, `why agrees L${+L} F${+F} M${+M} P${+P} A${+A}`);
    }
eq(ctx.heldWhy(false, false, false, true, true), "away", "why: away");
eq(ctx.heldWhy(true, false, false, true, true), "locked", "why: lock wins");
eq(ctx.heldWhy(false, false, false, false, true), "", "switch off: away does not hold");

// ── a timeline (seconds). The compositor's idle: no input for >= T s and no inhibitor. ──
function run(events, T, until, pauseOn) {
    // events: [t, kind, value]  kind: input | music | inhibit
    let lastInput = 0, music = false, inhibit = false, out = [], i = 0;
    for (let t = 0; t <= until; t++) {
        while (i < events.length && events[i][0] === t) {
            const [, k, v] = events[i++];
            if (k === "input") lastInput = t;
            else if (k === "music") music = v;
            else if (k === "inhibit") inhibit = v;
        }
        const idle = !inhibit && t - lastInput >= T;
        const a = ctx.away(idle, ctx.audible(false, false, music, false));
        out.push(ctx.fogHeld(false, false, false, pauseOn, a) ? 1 : 0);
    }
    return out;
}
const T = 300;
const ev = [[0, "input"], [100, "input"], [700, "input"],        // away 400..700, back at 700
            [800, "music", true], [1500, "music", false],         // music keeps it running past 1100 idle
            [1600, "inhibit", true], [2400, "inhibit", false],    // a video's inhibitor: never away
            [2500, "input"]];
const h = run(ev, T, 3000, true);
eq(h[399], 0, "299 s after input: running");
eq(h[400], 1, "300 s after input: held");
eq(h[699], 1, "still away at 699");
eq(h[700], 0, "input at 700: resumes in the same second");
eq(h[1100], 0, "idle 400 s but music playing: running");
eq(h[1499], 0, "music until 1500");
eq(h[1500], 1, "music stops while idle: held at once");
eq(h[1600], 0, "an inhibitor (video) ends idle");
eq(h[2399], 0, "inhibitor held the whole time");
eq(h[2400], 1, "inhibitor released, idle since 700: held");
eq(h[2500], 0, "input: running");
eq(h[2799], 0, "299 s after: running");
eq(h[2800], 1, "300 s after: held");
eq(run(ev, T, 3000, false).reduce((s, x) => s + x, 0), 0, "switch off: never held");

// ── the resume is a continuation: the held span does not advance sim time ──
// (Swirl's clock only advances inside a step; a step happens only while running.)
let simT = 0; const trace = [];
for (let t = 0; t < h.length; t++) { if (!h[t]) simT += 1; trace.push(simT); }
eq(trace[699] - trace[399], 0, "sim time frozen across the away span");
eq(trace[700] - trace[699], 1, "one ordinary step on resume, not a jump");

// ── Q-002c round 2: which pactl subscribe lines ask the beat tap for a look ──
eq(ctx.tapEvent("Event 'change' on sink-input #57"), true, "uncork/cork of a playback stream");
eq(ctx.tapEvent("Event 'new' on sink-input #58"), true, "a playback stream appears");
eq(ctx.tapEvent("Event 'remove' on sink-input #58"), true, "a playback stream goes");
eq(ctx.tapEvent("Event 'change' on server #-1"), true, "default sink changed");
eq(ctx.tapEvent("Event 'change' on sink #49"), true, "sink change = mute/unmute (the tap's answer depends on sink mute)");
eq(ctx.tapEvent("Event 'new' on sink #49"), true, "a sink appears");
eq(ctx.tapEvent("Event 'remove' on sink #49"), true, "a sink goes");
eq(ctx.tapEvent("Event 'change' on source #50"), false, "source chatter");
eq(ctx.tapEvent("Event 'new' on source-output #60"), false, "a capture stream (cava, the engine) is not playback");
eq(ctx.tapEvent("Event 'change' on client #12"), false, "client chatter");
eq(ctx.tapEvent("Event 'change' on card #45"), false, "card chatter");
eq(ctx.tapEvent("Event 'new' on sink-inputs-foo #1"), false, "no partial word match");
eq(ctx.tapEvent(""), false, "empty");
eq(ctx.tapEvent(undefined), false, "undefined");

console.log(fails ? `test_away_rule: ${fails} of ${n} FAILED` : `test_away_rule: all ${n} PASS`);
process.exit(fails ? 1 : 0);
