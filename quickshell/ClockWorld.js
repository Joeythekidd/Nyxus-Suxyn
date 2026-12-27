.pragma library
// ClockWorld.js — what the Clock widget shows besides the local time: the world-clock rows, the year line,
// the local zone name, and the agenda (timers, alarms, reminders). Pure functions, no QML state, so they
// run under node for the tests (the words arrive as an argument because qsTr lives in the host).
//
// The world-clock ZONES are ClockApp's: clock.json, read by clock-io.py `times`, which returns
// [{zone, city, utc}] with `utc` the zone's offset in minutes. This file only does the ticking sums
// ClockApp.rebuildTimes does (QML has no timezone database), in the same way.

function pad(n) { return (n < 10 ? "0" : "") + n; }

// a wall-clock time in the user's own format (Prefs.timeFmt: "h:mm AP" or "HH:mm")
function fmtTime(h, m, fmt) {
    if (/ap/i.test(fmt || "")) return ((h % 12) === 0 ? 12 : h % 12) + ":" + pad(m) + " " + (h < 12 ? "AM" : "PM");
    return pad(h) + ":" + pad(m);
}

// "+3h", "−5h", "+5:30": a zone's distance from here
function offsetText(mins, same) {
    if (mins === 0) return same;
    var a = Math.abs(mins), h = Math.floor(a / 60), m = a % 60;
    return (mins < 0 ? "−" : "+") + h + (m ? ":" + pad(m) : "h");
}

// "UTC−5", "UTC+5:30", "UTC"
function utcLabel(mins) {
    if (mins === 0) return "UTC";
    var a = Math.abs(mins), h = Math.floor(a / 60), m = a % 60;
    return "UTC" + (mins < 0 ? "−" : "+") + h + (m ? ":" + pad(m) : "");
}

// the machine's zone as a person names it: "EST · UTC−5". QML's Date carries no zone name, so `abbr` comes from
// clock-io.py (Python's zoneinfo, the tz database); without it the label is the offset alone.
function localZone(d, abbr) {
    var u = utcLabel(-d.getTimezoneOffset());
    return abbr ? abbr + " · " + u : u;
}

// ISO week, day of the year, days left in the year
function yearInfo(d) {
    var day = Date.UTC(d.getFullYear(), d.getMonth(), d.getDate());
    var jan1 = Date.UTC(d.getFullYear(), 0, 1);
    var doy = Math.round((day - jan1) / 86400000) + 1;
    var total = (d.getFullYear() % 4 === 0 && (d.getFullYear() % 100 !== 0 || d.getFullYear() % 400 === 0)) ? 366 : 365;
    var dow = (new Date(day).getUTCDay() + 6) % 7;                 // Mon = 0
    var thu = day + (3 - dow) * 86400000;                          // the Thursday of this ISO week
    var ty = new Date(thu).getUTCFullYear();
    var week = Math.floor((thu - Date.UTC(ty, 0, 1)) / 86400000 / 7) + 1;
    return { week: week, doy: doy, left: total - doy, total: total };
}

function dayFrac(d) { return (d.getHours() * 3600 + d.getMinutes() * 60 + d.getSeconds()) / 86400; }

// day / dawn / dusk / night for a zone's local hour (the same bands ClockApp uses)
// Which bands read as a dark sky. The table knows no real sunrise, only hours; what it must
// never do is hang a sun out at 9:52 PM (the owner, Dec 25). Dusk heads into night and reads
// dark; dawn heads into day and reads light. Every sun/moon drawn from a band goes through this.
function dark(b) { return b === "night" || b === "dusk"; }

function band(h) {
    return (h >= 9 && h < 18) ? "day" : (h >= 6 && h < 9) ? "dawn" : (h >= 18 && h < 22) ? "dusk" : "night";
}

// base: clock-io.py `times` -> [{zone, city, utc}]. words: {today, tomorrow, yesterday, same}
function zoneRows(base, nowMs, localOff, fmt, words) {
    var out = [], dayLocal = Math.floor((nowMs + localOff * 60000) / 86400000);
    for (var i = 0; i < (base || []).length; i++) {
        var z = base[i];
        var d = new Date(nowMs + z.utc * 60000);                   // read with the UTC getters
        var shift = Math.floor((nowMs + z.utc * 60000) / 86400000) - dayLocal;
        out.push({
            zone: z.zone, city: z.city, abbr: z.abbr || "",
            time: fmtTime(d.getUTCHours(), d.getUTCMinutes(), fmt),
            day: shift === 0 ? words.today : shift > 0 ? words.tomorrow : words.yesterday,
            dayShift: shift,
            off: offsetText(z.utc - localOff, words.same),
            band: band(d.getUTCHours())
        });
    }
    return out;
}

// "in 12 min", "in 5 h 15 min", "in 3 days"
function relText(ms, w) {
    var m = Math.max(1, Math.ceil(ms / 60000));
    if (m < 60) return w.inn + " " + m + " " + w.min;
    if (m < 1440) { var h = Math.floor(m / 60), r = m % 60; return w.inn + " " + h + " " + w.hr + (r ? " " + r + " " + w.min : ""); }
    var dd = Math.round(m / 1440);
    return w.inn + " " + dd + " " + (dd === 1 ? w.day : w.days);
}

function clockText(sec) {
    var s = Math.max(0, Math.ceil(sec));
    var h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60);
    return (h > 0 ? h + ":" + pad(m) : pad(m)) + ":" + pad(s % 60);
}

// timers: Reminders.timerList() (soonest first). upcoming: Reminders.upcoming(n), alarms and reminders.
// Timers first (they are the thing counting down), then what is coming up, at most `limit` rows.
// -> [{kind: "timer"|"alarm"|"reminder", title, when, rel, left}]
function agenda(timers, upcoming, nowMs, fmt, w, limit) {
    var out = [], i;
    for (i = 0; i < (timers || []).length; i++) {
        var t = timers[i];
        out.push({ kind: "timer", title: t.text || w.timer, when: "", rel: w.timer, left: clockText((t.ts - nowMs) / 1000) });
    }
    var today = new Date(nowMs), tm = new Date(nowMs + 86400000);
    function sameDay(a, b) { return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate(); }
    for (i = 0; i < (upcoming || []).length; i++) {
        var u = upcoming[i], d = new Date(u.ts);
        var day = sameDay(d, today) ? w.today : sameDay(d, tm) ? w.tomorrow : w.weekdays[d.getDay()] + " " + d.getDate();
        var tt = fmtTime(d.getHours(), d.getMinutes(), fmt);
        out.push({
            kind: u.kind === "alarm" ? "alarm" : "reminder",
            title: u.text || (u.kind === "alarm" ? w.alarm : w.reminder),
            when: day + " " + tt, rel: relText(u.ts - nowMs, w), left: ""
        });
    }
    return out.slice(0, limit || 3);
}
