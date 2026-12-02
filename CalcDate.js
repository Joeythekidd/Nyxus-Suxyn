.pragma library
// Date calculation for the Calculator's Date mode: the difference between two dates, and a date plus / minus
// years, months and days. Pure functions on y/m/d (month 1-12); dates are made at noon so a daylight-saving
// change never moves a day.

function mk(y, m, d) { return new Date(y, m - 1, d, 12, 0, 0, 0); }
function valid(y, m, d) {
    if (!(y >= 1 && y <= 9999) || !(m >= 1 && m <= 12) || !(d >= 1 && d <= 31)) return false;
    var x = mk(y, m, d);
    return x.getFullYear() === y && x.getMonth() === m - 1 && x.getDate() === d;
}
function daysBetween(a, b) { return Math.round((b.getTime() - a.getTime()) / 86400000); }
function dim(y, m) { return new Date(y, m, 0).getDate(); }

// calendar difference: whole years, then months, then days, from the earlier date to the later one
function diff(y1, m1, d1, y2, m2, d2) {
    var a = mk(y1, m1, d1), b = mk(y2, m2, d2), sign = 1;
    if (b < a) { var t = a; a = b; b = t; sign = -1; }
    // whole months first (a clamped month step: 31 Jan + 1 month = 28 Feb), then the days that are left
    function plus(n) {
        var t = a.getFullYear() * 12 + a.getMonth() + n;
        return new Date(Math.floor(t / 12), t % 12, Math.min(a.getDate(), dim(Math.floor(t / 12), t % 12 + 1)), 12, 0, 0, 0);
    }
    var n = (b.getFullYear() - a.getFullYear()) * 12 + (b.getMonth() - a.getMonth());
    if (plus(n) > b) n -= 1;
    var yy = Math.floor(n / 12), mm = n % 12, dd = daysBetween(plus(n), b);
    var total = daysBetween(a, b);
    // weekdays (Mon-Fri) counted from the earlier date, the later date excluded
    var full = Math.floor(total / 7), rest = total % 7, wk = full * 5, dow = a.getDay();
    for (var i = 0; i < rest; i++) { var w = (dow + i) % 7; if (w !== 0 && w !== 6) wk++; }
    return { years: yy, months: mm, days: dd, total: total, weeks: Math.floor(total / 7), weekDays: total % 7,
             business: wk, backwards: sign < 0 };
}
// a date plus (sign 1) or minus (sign -1) years, months and days. Years and months move the month first
// and keep the day where it exists (31 Jan + 1 month = 28/29 Feb), then the days are added.
function add(y, m, d, sign, yrs, mos, dys) {
    var tot = (y * 12 + (m - 1)) + sign * (yrs * 12 + mos);
    var ny = Math.floor(tot / 12), nm = tot % 12;
    var nd = Math.min(d, dim(ny, nm + 1));
    var r = new Date(ny, nm, nd + sign * dys, 12, 0, 0, 0);
    return { y: r.getFullYear(), m: r.getMonth() + 1, d: r.getDate(), dow: r.getDay(), date: r };
}
function plural(n, one, many) { return n + " " + (n === 1 ? one : many); }
function words(df) {
    var p = [];
    if (df.years) p.push(plural(df.years, "year", "years"));
    if (df.months) p.push(plural(df.months, "month", "months"));
    if (df.days || p.length === 0) p.push(plural(df.days, "day", "days"));
    return p.join(", ");
}
