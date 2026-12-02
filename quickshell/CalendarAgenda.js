.pragma library
// CalendarAgenda.js — what the Calendar widget shows besides the month: the day's schedule, what is coming
// up, the category dots under the day numbers, and the month's category counts. Pure functions, no QML
// state, so they run under node for the tests (the words arrive as an argument because qsTr lives in the
// host).
//
// THE DATA IS CALENDAR APP'S. `events` is the `events` array of calendar-io.py `range` (the one call
// CalendarApp makes): [{id, title, category, iso, allDay, start, endTime, location, repeat, done, kind}],
// recurrences already expanded. `rems` are Reminders.qml items (what CalendarApp lists under a day), `notes`
// the days of note (Holidays.qml: holidays, observances, clock changes), `dues` the Sticky lines that carry a
// due day. Nothing here reads a file or starts a process.

function pad(n) { return (n < 10 ? "0" : "") + n; }

// a wall-clock time in the user's own format (Prefs.timeFmt: "h:mm AP" or "HH:mm")
function fmtTime(h, m, fmt) {
    if (/ap/i.test(fmt || "")) return ((h % 12) === 0 ? 12 : h % 12) + ":" + pad(m) + " " + (h < 12 ? "AM" : "PM");
    return pad(h) + ":" + pad(m);
}
function isoOf(d) { return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()); }
function minsOf(hhmm) {
    var p = String(hhmm || "").split(":");
    return p.length === 2 ? parseInt(p[0], 10) * 60 + parseInt(p[1], 10) : -1;
}
function fmtMins(mn, fmt) { return fmtTime(Math.floor(mn / 60) % 24, mn % 60, fmt); }

// "in 12 min", "in 5 h 15 min", "in 3 days"
function relText(mins, w) {
    var m = Math.max(1, Math.ceil(mins));
    if (m < 60) return w.inn + " " + m + " " + w.min;
    if (m < 1440) { var h = Math.floor(m / 60), r = m % 60; return w.inn + " " + h + " " + w.hr + (r ? " " + r + " " + w.min : ""); }
    var dd = Math.round(m / 1440);
    return w.inn + " " + dd + " " + (dd === 1 ? w.day : w.days);
}

// "Tomorrow" / "Mon 30" within a week, "Dec 25" beyond it
function dayLabel(iso, todayIso, w) {
    var t = new Date(todayIso + "T00:00:00"), d = new Date(iso + "T00:00:00");
    var diff = Math.round((d.getTime() - t.getTime()) / 86400000);
    if (diff === 0) return w.today;
    if (diff === 1) return w.tomorrow;
    if (diff < 7) return w.weekdays[d.getDay()] + " " + d.getDate();
    return w.months[d.getMonth()] + " " + d.getDate();
}

function blank(id, title, cat, iso, kind, where) {
    return { id: id, title: title, cat: cat, iso: iso, allDay: true, kind: kind, where: where || "", repeat: false, done: false,
             minS: -1, minE: -1, start: "", end: "", state: "later", rel: "" };
}

// One calendar event as a row. `cat` is Calendar's category id; "Reminder", "Holiday" and "Note" are the
// three things that are not events (the host colours those from its own tokens).
function rowOf(ev, fmt) {
    var s = minsOf(ev.start), e = minsOf(ev.endTime);
    var all = !!ev.allDay || s < 0;
    return {
        id: ev.id || "", title: ev.title || "", cat: ev.category || "General", iso: ev.iso, allDay: all,
        kind: ev.kind || "event", where: ev.location || "", repeat: (ev.repeat || "none") !== "none", done: !!ev.done,
        minS: all ? -1 : s, minE: (all || e < 0) ? -1 : e,
        start: all ? "" : fmtMins(s, fmt), end: (all || e < 0) ? "" : fmtMins(e, fmt),
        state: "later", rel: ""
    };
}

// What is on a day, as rows: days of note and notes due first, then all-day events, then the timed ones in
// order. A reminder with a `ref` is the ALERT for an agenda event, not an entry of its own (CalendarApp's own
// rule, eventsOn), and a timer is not a calendar entry.
function dayRows(iso, events, rems, notes, dues, fmt) {
    var out = [], i, seen = {};
    for (i = 0; i < (notes || []).length; i++)
        if (notes[i].iso === iso) { var nr = blank("n" + i, notes[i].name, "Holiday", iso, "note", notes[i].note); nr.hk = notes[i].kind || ""; out.push(nr); }
    for (i = 0; i < (dues || []).length; i++)
        if (dues[i].iso === iso) out.push(blank("d" + i, dues[i].text, "Note", iso, "due", ""));
    for (i = 0; i < (events || []).length; i++) {
        if (events[i].iso !== iso) continue;
        if (events[i].id) seen[events[i].id] = true;
        out.push(rowOf(events[i], fmt));
    }
    for (i = 0; i < (rems || []).length; i++) {
        var r = rems[i], d = new Date(r.ts);
        if (isoOf(d) !== iso || r.ref || r.kind === "timer" || (r.id && seen[r.id])) continue;
        out.push(rowOf({ id: r.id, title: r.text, category: "Reminder", iso: iso, allDay: false, kind: "reminder", done: !!r.done,
                         start: pad(d.getHours()) + ":" + pad(d.getMinutes()), endTime: "", repeat: r.recur }, fmt));
    }
    function rank(x) { return (x.kind === "note" || x.kind === "due") ? 0 : (x.allDay ? 1 : 2); }
    out.sort(function (a, b) { return rank(a) !== rank(b) ? rank(a) - rank(b) : a.minS - b.minS; });
    return out;
}

// Mark each row of TODAY: past / now / next / later, and how long to go. An entry with no end counts as half
// an hour long for this, and a reminder as a moment.
function markToday(rows, nowMs, w) {
    var nowD = new Date(nowMs), nm = nowD.getHours() * 60 + nowD.getMinutes(), nextSeen = false, next = null, left = 0;
    for (var i = 0; i < rows.length; i++) {
        var r = rows[i];
        if (r.allDay) { r.state = r.done ? "past" : "allday"; continue; }
        var end = r.minE >= 0 ? r.minE : (r.kind === "reminder" ? r.minS + 1 : r.minS + 30);
        if (r.done || end <= nm) r.state = "past";
        else if (r.minS <= nm) { r.state = "now"; left++; r.rel = w.now; }
        else {
            left++;
            r.rel = relText(r.minS - nm, w);
            if (!nextSeen) { nextSeen = true; r.state = "next"; next = r; }
        }
    }
    return { left: left, next: next };
}

// The widget's whole data set.
//  o: {events, rems, notes, dues, nowMs, focusIso, fmt, w, dayMax, pastKeep, upLimit, upDays}
//  w: {today, tomorrow, inn, min, hr, day, days, now, weekdays[7], months[12]}
// -> { todayIso, focusIso, focusIsToday, day: [rows], dayView (what fits), dayEarlier, dayMore, dayN, left, next, up: [rows + dayLabel + first], upMore,
//      dots: {"29": [cat,...]}, cats: [{id, n}], monthN }
function build(o) {
    var nowD = new Date(o.nowMs), todayIso = isoOf(nowD);
    var focus = o.focusIso || todayIso, isToday = focus === todayIso;
    var day = dayRows(focus, o.events, o.rems, o.notes, o.dues, o.fmt);
    var info = { left: 0, next: null }, p;
    if (isToday) info = markToday(day, o.nowMs, o.w);
    else if (focus < todayIso) for (p = 0; p < day.length; p++) day[p].state = "past";

    // what is coming up: the days after today (not the picked day, which is on show above it). Two weeks,
    // reaching further only while the list is short, so a quiet fortnight still shows the next day of note.
    var up = [], upAll = 0, lastIso = "", lim = o.upLimit || 4, reach = o.upDays || 14, maxReach = o.upMax || 45;
    for (var k = 1; k <= maxReach; k++) {
        if (k > reach && up.length >= lim) break;
        var di = isoOf(new Date(nowD.getFullYear(), nowD.getMonth(), nowD.getDate() + k));
        if (di === focus) continue;
        var rows = dayRows(di, o.events, o.rems, o.notes, o.dues, o.fmt);
        for (var j = 0; j < rows.length; j++) {
            upAll++;
            if (up.length >= lim) continue;
            rows[j].dayLabel = dayLabel(di, todayIso, o.w);
            rows[j].first = di !== lastIso;
            lastIso = di;
            up.push(rows[j]);
        }
    }

    // the dots under this month's day numbers, and which categories the month uses
    var ym = todayIso.slice(0, 7), dots = {}, cnt = {}, monthN = 0;
    for (var e = 0; e < (o.events || []).length; e++) {
        var ev = o.events[e];
        if (String(ev.iso).slice(0, 7) !== ym) continue;
        var dn = String(parseInt(String(ev.iso).slice(8, 10), 10)), c = ev.category || "General";
        if (!dots[dn]) dots[dn] = [];
        if (dots[dn].indexOf(c) < 0 && dots[dn].length < 3) dots[dn].push(c);
        cnt[c] = (cnt[c] || 0) + 1;
        monthN++;
    }
    var cats = [];
    for (var id in cnt) cats.push({ id: id, n: cnt[id] });
    cats.sort(function (a, b) { return b.n - a.n || (a.id < b.id ? -1 : 1); });

    var dayN = 0;
    for (var q = 0; q < day.length; q++) if (day[q].kind !== "note" && day[q].kind !== "due") dayN++;

    // what fits: on today the rows already gone by step aside (the last one stays for context) so the room goes
    // to what is still ahead; any other day shows its first rows
    var dayMax = o.dayMax || 5, view = [], earlier = 0, more = 0;
    if (isToday) {
        var pastIdx = [], t;
        for (t = 0; t < day.length; t++) if (day[t].state === "past" && !day[t].allDay) pastIdx.push(t);
        var drop = {}, nDrop = Math.max(0, pastIdx.length - (o.pastKeep === undefined ? 1 : o.pastKeep));
        for (t = 0; t < nDrop; t++) drop[pastIdx[t]] = true;
        earlier = nDrop;
        for (t = 0; t < day.length; t++) if (!drop[t]) view.push(day[t]);
    } else view = day.slice();
    more = Math.max(0, view.length - dayMax);
    view = view.slice(0, dayMax);
    return { todayIso: todayIso, focusIso: focus, focusIsToday: isToday, day: day, dayView: view, dayEarlier: earlier, dayMore: more,
             dayN: dayN, left: info.left, next: info.next,
             up: up, upMore: Math.max(0, upAll - up.length), dots: dots, cats: cats, monthN: monthN };
}
