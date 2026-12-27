.pragma library
// Nyxus Suxyn — the music view INSIDE the fog bar: its choreography.
//
// Owner direction, 2026-11-28 (bar lane):
//   §1 "Show only the current synced lyric line … Each line EMERGES from the
//       fog: it starts blurred, faint and slightly deep in the fog, then comes
//       forward until it's sharp and clear on its timestamp. It holds while
//       sung, then DISSOLVES back into the fog (blurs, fades, sinks) as the
//       next line emerges."
//   §2 "Notes spawn at the bottom inside the fog, drift upward with slight
//       sway, become clearest mid-rise, then dissolve into the fog near the
//       top … Spawn rate and brightness follow the music's energy."
//   §3 "Flash strength comes from the beat … position varies across the bar
//       … Bigger hits light more of the cloud."
//
// Pure arithmetic and nothing else, for the reason LyricPhrase.js gives: it
// can be RUN. FogMusic.qml runs it in the shell; the concept page and the lab
// run this same file in a browser, so what was looked at and approved is the
// curve that ships and not a re-typing of it.
//
//
// ⚠ THE BRIEF THIS FILE OBEYS NOW (owner, 2026-11-28, five reference images;
// it replaces the fade, the erosion and the lyrics-off reuse before it):
//   ARRIVE  the line starts deep inside the fog, blurred, partly hidden
//   FORM    smoke wisps gather and condense into the letter shapes
//   HOLD    the text glows in the fog's palette, smoke round and through it
//   LEAVE   letters disintegrate into smoke trails that stream away
//           sideways, letter by letter. Never darker.
//   "Notes: same form/leave behaviour, smaller."
//
// HOW it looks is the fog shader's (swirl_view.frag § THINGS MADE OF SMOKE).
// This file only says WHEN: a thing's `stage`,
//       0 not yet there … 0.5 formed and held … 1 gone,
// which is all the shader is told about it, and the small drift toward the
// viewer while it arrives.
//   stage  as above        s  scale        a  presence (1; the ends only)

var LINE_IN = 1.10;     // s: arrive and form; it is formed ON its stamp
var LINE_OUT = 1.30;    // s: the last letter's trail has gone by then
var LINE_LEAD = 1.35;   // s before the next line's stamp that this one starts to go
var LINE_MIN_HOLD = 0.35;

function _c(x) { return x < 0 ? 0 : (x > 1 ? 1 : x); }
function _s(x) { x = _c(x); return x * x * (3 - 2 * x); }

// One lyric line at song time `t` (s). `start`/`end` are its own stamps and
// `nextStart` the next line's (< 0 = there is none). null = not on the bar.
function line(t, start, end, nextStart) {
    var in0 = start - LINE_IN;
    if (t < in0) return null;
    var leave = end;
    if (nextStart >= 0 && nextStart - LINE_LEAD < leave) leave = nextStart - LINE_LEAD;
    if (leave < start + LINE_MIN_HOLD) leave = start + LINE_MIN_HOLD;
    if (t > leave + LINE_OUT) return null;
    var e = _c((t - in0) / LINE_IN), l = _c((t - leave) / LINE_OUT);
    // "Lyrics sit INSIDE the fog layer: partly hidden, softly lit from
    // within, fog drifting in front, then emerging clearer as the line is
    // sung" (owner, 2026-11-28). So a line is not finished on its stamp: it
    // has formed enough to read (stage 0.40) and goes on clearing while it
    // is sung, over the first part of its own length.
    var clear = _s((t - start) / Math.max(0.5, Math.min(1.8, 0.5 * (leave - start))));
    var st = e < 0.3 ? 0.25 * 0.40 * (e / 0.3) : 0.40 * (0.25 + 0.75 * _s((e - 0.3) / 0.7));
    return {
        a: _c(e * 5) * _c((1 - l) * 12),
        stage: l > 0 ? 0.5 + 0.5 * l : (t < start ? st : 0.40 + 0.10 * clear),
        s: 0.86 + 0.14 * e
    };
}

// The title, once, for a song with no lyric timeline: `since` = s since the
// track changed. (Not a "No lyrics found" label.)
function title(since) { return line(since, 2.6 + LINE_IN, 7.4, -1); }

// One note: `t` s into a life of `life` s, `seed` = 0…1 its own. The same
// form and leave, smaller.   y 0…1 of a short climb · x px of sway
var NOTE_IN = 0.90, NOTE_OUT = 1.20;
function note(t, life, seed) {
    var u = _c(t / life), o = _c((t - (life - NOTE_OUT)) / NOTE_OUT);
    return {
        a: _c(t * 6) * _c((life - t) * 10),
        stage: o > 0 ? 0.5 + 0.5 * o : 0.5 * _s(t / NOTE_IN),
        y: u,
        x: (3 + 7 * u) * Math.sin(seed * 6.2831853 + u * (3.0 + 2.0 * ((seed * 7.31) % 1))),
        s: 0.70 + 0.40 * (1 - (1 - u) * (1 - u))
    };
}
function noteLife(seed) { return 3.4 + 2.6 * seed; }                    // s
function noteRate(energy) { return 0.22 + 2.0 * _c(energy); }           // notes / s (fewer, larger: each is a plume now)
function noteGain(energy) { return 0.72 + 0.28 * _c(energy * 1.3); }    // brightness at birth

// Lightning. A kick is a strike in proportion to it; a transient that is not
// a kick is a flicker. Levels are what Swirl.strike() takes (and it lights
// more of the cloud the higher they are).
function strikeFromKick(kick, bass) { return _c(0.22 + 0.40 * _c(kick) + 0.38 * _c(bass)); }
function strikeFromTransient(pulse, high) { return 0.16 + 0.14 * _c(pulse) + 0.14 * _c(high); }
// Somewhere along the bar that is not where the last one was. r1, r2 = 0…1.
function strikeX(prev, r1, r2) {
    var x = 0.05 + 0.90 * r1;
    if (Math.abs(x - prev) < 0.20) { x = prev + (r2 < 0.5 ? -1 : 1) * (0.22 + 0.30 * r1); }
    if (x < 0.05) x += 0.60; if (x > 0.95) x -= 0.60;
    return x;
}
