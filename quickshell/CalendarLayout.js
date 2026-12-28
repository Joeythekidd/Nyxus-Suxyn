.pragma library
// CalendarLayout.js — the geometry of a timed day, as pure functions (no QML state, no Qt types) so the
// layout that decides where events go and how overlapping ones sit side by side can be run and tested under
// node. CalTimeGrid.qml draws what these return and does nothing clever of its own.

var DAY = 24 * 60;

function pad(n) { return (n < 10 ? "0" : "") + n; }

// "09:30" -> 570, anything else -> -1
function minutesOf(hhmm) {
    var m = /^(\d{1,2}):(\d{2})$/.exec(String(hhmm || ""));
    if (!m) return -1;
    var h = parseInt(m[1], 10), mi = parseInt(m[2], 10);
    return (h < 24 && mi < 60) ? h * 60 + mi : -1;
}

function hhmm(min) {
    var m = Math.max(0, Math.min(DAY, Math.round(min)));
    return pad(Math.floor(m / 60) % 24) + ":" + pad(m % 60);
}

function snap(min, step) { return Math.round(min / step) * step; }
function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

// An event's span on the day, in minutes. A timed event with no end is half an hour long (the widget's rule,
// CalendarAgenda.markToday). An end at or before the start, or one that runs past midnight, is cut to the day.
function spanOf(ev, defaultLen) {
    var s = minutesOf(ev.start);
    if (s < 0) return null;
    var e = minutesOf(ev.endTime);
    if (e <= s) e = s + (defaultLen || 30);
    e = Math.min(e, DAY);
    if (e <= s) s = Math.max(0, DAY - (defaultLen || 30)), e = DAY;
    return { s: s, e: e };
}

// Lay one day's timed events out side by side where they overlap.
//
// The Google/Apple rule: sort by start (longer first on a tie); sweep into CLUSTERS of events that overlap,
// directly or through a chain; inside a cluster give each event the leftmost column that is free at its
// start; the cluster is as wide (in columns) as its busiest moment; then let an event widen to the right over
// columns that stay empty for its whole length, so a lone event beside a crowd is not squeezed.
//
//   evs  -> [{ ev, s, e, col, cols, span }]   col 0-based, cols = columns in its cluster,
//                                              span = columns it covers (>= 1)
function layoutDay(evs, defaultLen) {
    var rows = [];
    for (var i = 0; i < evs.length; i++) {
        var sp = spanOf(evs[i], defaultLen);
        if (sp) rows.push({ ev: evs[i], s: sp.s, e: sp.e, col: 0, cols: 1, span: 1 });
    }
    rows.sort(function (a, b) { return a.s !== b.s ? a.s - b.s : (b.e - b.s) - (a.e - a.s); });

    var cluster = [], clusterEnd = -1;
    function flush() {
        if (!cluster.length) return;
        var colEnds = [];                       // end minute of the last event in each column
        for (var k = 0; k < cluster.length; k++) {
            var r = cluster[k], placed = false;
            for (var c = 0; c < colEnds.length; c++) {
                if (colEnds[c] <= r.s) { r.col = c; colEnds[c] = r.e; placed = true; break; }
            }
            if (!placed) { r.col = colEnds.length; colEnds.push(r.e); }
        }
        var n = colEnds.length;
        for (var j = 0; j < cluster.length; j++) {
            var q = cluster[j];
            q.cols = n;
            var span = 1;
            for (var c2 = q.col + 1; c2 < n; c2++) {
                var blocked = false;
                for (var m = 0; m < cluster.length; m++) {
                    var o = cluster[m];
                    if (o !== q && o.col === c2 && o.s < q.e && o.e > q.s) { blocked = true; break; }
                }
                if (blocked) break;
                span++;
            }
            q.span = span;
        }
        cluster = [];
    }
    for (var x = 0; x < rows.length; x++) {
        if (cluster.length && rows[x].s >= clusterEnd) { flush(); clusterEnd = -1; }
        cluster.push(rows[x]);
        clusterEnd = Math.max(clusterEnd, rows[x].e);
    }
    flush();
    return rows;
}

// Pixel box of a laid-out row inside a column `w` px wide, `hourH` px per hour. Everything is rounded to whole
// pixels: a bare fraction lands on half a pixel and draws soft. `gap` is the space left between neighbours.
function box(row, w, hourH, gap, minH) {
    var cw = w / row.cols;
    var x = Math.round(row.col * cw);
    var right = Math.round((row.col + row.span) * cw);
    var y = Math.round(row.s * hourH / 60);
    var h = Math.max(minH || 18, Math.round((row.e - row.s) * hourH / 60) - 1);
    return { x: x + gap, y: y, w: Math.max(8, right - x - gap), h: h };
}

// Which events of `evs` fall on `iso`, split into the all-day band and the timed list, with the search and the
// hidden-calendar filter already applied by the caller.
function splitDay(evs, iso) {
    var allDay = [], timed = [];
    for (var i = 0; i < evs.length; i++) {
        var e = evs[i];
        if (e.iso !== iso) continue;
        // all-day events, and timed ones that run a day or more (shown as bars, as every calendar does)
        if (e.allDay || e.banded || minutesOf(e.start) < 0) allDay.push(e); else timed.push(e);
    }
    return { allDay: allDay, timed: timed };
}

// "7 AM" / "07:00" for the gutter. `ap` true -> 12-hour.
function hourLabel(h, ap) {
    if (!ap) return pad(h) + ":00";
    var hh = h % 12 === 0 ? 12 : h % 12;
    return hh + " " + (h < 12 ? "AM" : "PM");
}

// "9:30 AM" / "09:30" from minutes.
function timeLabel(min, ap) {
    var m = clamp(Math.round(min), 0, DAY), h = Math.floor(m / 60) % 24, mi = m % 60;
    if (!ap) return pad(h) + ":" + pad(mi);
    return ((h % 12) === 0 ? 12 : h % 12) + ":" + pad(mi) + " " + (h < 12 ? "AM" : "PM");
}

// "9:30 – 10:15 AM" / "11:30 AM – 1:00 PM" / "09:30 – 10:15": a time span as short as it can be said. In 12-hour
// time the period is written once when both ends share it.
function spanLabel(s, e, ap) {
    if (e <= s) return timeLabel(s, ap);
    if (!ap) return timeLabel(s, false) + " – " + timeLabel(e, false);
    var a = timeLabel(s, true), b = timeLabel(e, true);
    return a.slice(-2) === b.slice(-2) ? a.slice(0, -3) + " – " + b : a + " – " + b;
}

// The seven days of the week that holds `y,m,d`, starting on `weekStart` (1 = Monday, 0 = Sunday).
function weekOf(y, m, d, weekStart) {
    var dt = new Date(y, m, d);
    var back = (dt.getDay() - weekStart + 7) % 7;
    var out = [];
    for (var i = 0; i < 7; i++) {
        var x = new Date(y, m, d - back + i);
        out.push({ y: x.getFullYear(), m: x.getMonth(), d: x.getDate(),
                   iso: x.getFullYear() + "-" + pad(x.getMonth() + 1) + "-" + pad(x.getDate()), dow: x.getDay() });
    }
    return out;
}

// What to call a span of days in the toolbar: "23 – 29 Nov 2026", "29 Nov – 5 Dec 2026", "30 Dec 2026 – 5 Jan 2027".
function rangeLabel(days, monthShort) {
    var a = days[0], b = days[days.length - 1];
    if (a.y !== b.y) return a.d + " " + monthShort[a.m] + " " + a.y + " – " + b.d + " " + monthShort[b.m] + " " + b.y;
    if (a.m !== b.m) return a.d + " " + monthShort[a.m] + " – " + b.d + " " + monthShort[b.m] + " " + b.y;
    return a.d + " – " + b.d + " " + monthShort[b.m] + " " + b.y;
}

// How many weeks a month needs (4–6), counting from `weekStart`.
function weeksIn(y, m, weekStart) {
    var first = (new Date(y, m, 1).getDay() - weekStart + 7) % 7;
    var days = new Date(y, m + 1, 0).getDate();
    return Math.ceil((first + days) / 7);
}

// ── THE DAY CELL OF THE MONTH ───────────────────────────────────────────────
// Under the date number a day carries, top to bottom: its days of note (a holiday, a clock change) on lines of
// their own across the whole cell, then its events (one-line pills, or dots when the cell is too low for a pill).
// The names used to stand beside the number and were cut after a few letters while the cell below was empty.
//   pillTop / pillH   where the first event row starts in a day without a name, and one row's height
//   dotsH             the band the event dots need at the foot of a low cell
//   pillH2            one event with a second line (its time and place)
//   foot / gap        kept free at the foot of the cell; between the names and the first event row
var CELL = { pillTop: 24, pillH: 18, pillH2: 31, dotsH: 14, foot: 2, gap: 1, minW: 56 };

// How many lines the names of a day may take.
//   h          the cell's height            noteTop     where the first line of a name starts
//   lineH      one line of a name           events      how many events the day has
// An empty day gives them the whole cell. A day with events gives them one line, and every further line that
// costs the events no row: the rows are counted first, as many as fit under a one-line name, never more than the
// day has. A cell too low for one line and one event row shows its events (as dots) and names only what fits
// above them.
function noteBudget(h, noteTop, lineH, events) {
    if (!(lineH > 0)) return 0;
    var free = h - noteTop - CELL.foot;
    if (events <= 0) return Math.max(0, Math.floor(free / lineH));
    if (free < lineH + CELL.gap + CELL.pillH) return Math.max(0, Math.floor((free - CELL.dotsH) / lineH));
    var rows = Math.min(events, Math.floor((free - lineH - CELL.gap) / CELL.pillH));
    return Math.max(1, Math.floor((free - CELL.gap - rows * CELL.pillH) / lineH));
}

// Where the event rows start under names that end at `noteBottom` (0 = the day shows none), and how many fit from there.
function pillTop(noteBottom) {
    return noteBottom > 0 ? Math.max(CELL.pillTop, Math.ceil(noteBottom) + CELL.gap) : CELL.pillTop;
}
function pillRoom(h, top) { return Math.max(0, Math.floor((h - top - CELL.foot) / CELL.pillH)); }
