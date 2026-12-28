.pragma library
// Nyxus Mail — the pure logic (Q-039a2, 2026-12-04): search words, snooze / send-later times, the forgotten-attachment
// check, mailto: links, From identities, rich-text helpers. No QML, no strings for people (those are qsTr in Mail.qml),
// so tests/test_mail_logic.js can run it under node.

// ── search: "from:ada has:attachment is:unread after:2026-11-01 lunch" ──────────────────────────────────────────────
// -> { from:[], to:[], subject:[], words:[], unread, read, starred, attach, after, before, larger, everywhere, vip,
//      chips:[{k, v}] }   (after / before in seconds since 1970)
function parseQuery(s, nowMs) {
    var q = { from: [], to: [], subject: [], words: [], chips: [] };
    var now = nowMs || Date.now();
    var re = /(\w+):(?:"([^"]*)"|(\S+))|"([^"]*)"|(\S+)/g, m;
    while ((m = re.exec(String(s || ""))) !== null) {
        var k = (m[1] || "").toLowerCase(), v = m[2] !== undefined ? m[2] : (m[3] !== undefined ? m[3] : "");
        if (!k) { var w = m[4] !== undefined ? m[4] : m[5]; if (w && w.length) q.words.push(w); continue; }
        var lv = v.toLowerCase();
        if (k === "from" || k === "to" || k === "subject") { if (v.length) { q[k].push(v); q.chips.push({ k: k, v: v }); } }
        else if (k === "has" && /^(attachment|attachments|attach|file|files)$/.test(lv)) { q.attach = true; q.chips.push({ k: "has", v: "attachment" }); }
        else if (k === "is" && lv === "unread") { q.unread = true; q.chips.push({ k: "is", v: "unread" }); }
        else if (k === "is" && lv === "read") { q.read = true; q.chips.push({ k: "is", v: "read" }); }
        else if (k === "is" && /^(starred|flagged|star)$/.test(lv)) { q.starred = true; q.chips.push({ k: "is", v: "starred" }); }
        else if (k === "is" && lv === "vip") { q.vip = true; q.chips.push({ k: "is", v: "vip" }); }
        else if (k === "in" && /^(anywhere|all|everywhere)$/.test(lv)) { q.everywhere = true; q.chips.push({ k: "in", v: "anywhere" }); }
        else if ((k === "after" || k === "since" || k === "before") && parseDay(v) !== null) {
            q[k === "before" ? "before" : "after"] = parseDay(v) / 1000; q.chips.push({ k: k === "since" ? "after" : k, v: v });
        } else if ((k === "newer_than" || k === "older_than") && /^\d+[dwmy]$/.test(lv)) {
            var n = parseInt(lv, 10), u = lv.slice(-1), days = u === "d" ? n : u === "w" ? n * 7 : u === "m" ? n * 30 : n * 365;
            q[k === "newer_than" ? "after" : "before"] = (now - days * 86400000) / 1000; q.chips.push({ k: k, v: v });
        } else if (k === "larger" && /^\d+(k|m|kb|mb)?$/.test(lv)) {
            var b = parseInt(lv, 10) * (/m/.test(lv) ? 1048576 : /k/.test(lv) ? 1024 : 1);
            q.larger = b; q.chips.push({ k: "larger", v: v });
        } else q.words.push(m[0]);
    }
    return q;
}
// "2026-11-01", "2026/11/01", "today", "yesterday" -> ms at local midnight, or null
function parseDay(v) {
    var s = String(v || "").toLowerCase(), d = new Date();
    if (s === "today") return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
    if (s === "yesterday") return new Date(d.getFullYear(), d.getMonth(), d.getDate() - 1).getTime();
    var m = /^(\d{4})[-\/.](\d{1,2})[-\/.](\d{1,2})$/.exec(s);
    if (!m) return null;
    var t = new Date(parseInt(m[1], 10), parseInt(m[2], 10) - 1, parseInt(m[3], 10));
    return isNaN(t.getTime()) ? null : t.getTime();
}
function hasFilters(q) {
    return !!(q && (q.from.length || q.to.length || q.subject.length || q.unread || q.read || q.starred || q.attach || q.after || q.before || q.larger || q.vip));
}
// a cached row against a parsed query (the same rules as mail-io.py local_match)
function matches(q, m, vipSet) {
    function has(v) { v = String(v).toLowerCase(); for (var i = 1; i < arguments.length; i++) if (String(arguments[i] || "").toLowerCase().indexOf(v) >= 0) return true; return false; }
    var f = m.from || {}, tos = (m.to || []).concat(m.cc || []), i, j;
    for (i = 0; i < q.from.length; i++) if (!has(q.from[i], f.email, f.name)) return false;
    for (i = 0; i < q.to.length; i++) { var hit = false; for (j = 0; j < tos.length; j++) if (has(q.to[i], tos[j].email, tos[j].name)) hit = true; if (!hit) return false; }
    for (i = 0; i < q.subject.length; i++) if (!has(q.subject[i], m.subject)) return false;
    for (i = 0; i < q.words.length; i++) {
        var w = q.words[i], names = tos.map(function (x) { return (x.name || "") + " " + (x.email || ""); }).join(" ");
        if (!has(w, m.subject, f.email, f.name, m.snippet, names, (m.labels || []).join(" "))) return false;
    }
    if (q.unread && m.seen) return false;
    if (q.read && !m.seen) return false;
    if (q.starred && !m.flagged) return false;
    if (q.attach && !m.attach) return false;
    if (q.after && (m.date || 0) < q.after) return false;
    if (q.before && (m.date || 0) >= q.before) return false;
    if (q.larger && (m.size || 0) <= q.larger) return false;
    if (q.vip && !(vipSet && vipSet[String(f.email || "").toLowerCase()])) return false;
    return true;
}
// what the server is asked (mail-io search): the same query minus the chips
function serverQuery(q) {
    var o = {};
    ["from", "to", "subject", "words"].forEach(function (k) { if (q[k] && q[k].length) o[k] = q[k]; });
    ["unread", "read", "starred", "attach", "after", "before", "larger"].forEach(function (k) { if (q[k]) o[k] = q[k]; });
    return o;
}

// ── times for snooze, reminders and send later ──────────────────────────────────────────────────────────────────────
function at(d, h, mi) { var t = new Date(d.getFullYear(), d.getMonth(), d.getDate(), h, mi || 0, 0, 0); return t.getTime(); }
// [{id, when}] — the ids get their words in Mail.qml. Only times in the future.
function laterChoices(nowMs) {
    var now = new Date(nowMs || Date.now()), out = [], h = now.getHours();
    if (h < 17) out.push({ id: "later", when: Math.max(nowMs + 3 * 3600000, at(now, Math.min(h + 3, 18))) });
    if (h < 19) out.push({ id: "evening", when: at(now, 19) });
    var tom = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
    out.push({ id: "tomorrow", when: at(tom, 8) });
    var dow = now.getDay();                                   // 0 Sunday .. 6 Saturday
    if (dow >= 1 && dow <= 4) out.push({ id: "weekend", when: at(new Date(now.getFullYear(), now.getMonth(), now.getDate() + (6 - dow)), 9) });
    var toMon = ((8 - dow) % 7) || 7;
    out.push({ id: "nextweek", when: at(new Date(now.getFullYear(), now.getMonth(), now.getDate() + toMon), 8) });
    return out.filter(function (c) { return c.when > (nowMs || Date.now()); });
}
// the next 14 days for the date picker: [{ms, dow, day, month, rel}]  rel 0 = today, 1 = tomorrow
function nextDays(nowMs, n) {
    var now = new Date(nowMs || Date.now()), out = [];
    for (var i = 0; i < (n || 14); i++) {
        var d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + i);
        out.push({ ms: d.getTime(), dow: d.getDay(), day: d.getDate(), month: d.getMonth(), rel: i });
    }
    return out;
}
// "13:30" -> [13, 30] or null
function parseTime(s) {
    var m = /^\s*(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s*$/i.exec(String(s || ""));
    if (!m) return null;
    var h = parseInt(m[1], 10), mi = m[2] ? parseInt(m[2], 10) : 0, ap = (m[3] || "").toLowerCase();
    if (ap === "pm" && h < 12) h += 12;
    if (ap === "am" && h === 12) h = 0;
    return h > 23 || mi > 59 ? null : [h, mi];
}

// ── writing ─────────────────────────────────────────────────────────────────────────────────────────────────────────
// "I've attached the file" with no file: the words that give it away (quoted lines and the signature do not count)
var ATTACH_WORDS = /\b(attach(ed|ing|ment|ments)?|enclosed|i('ve| have) included the|see the (file|document|pdf)|pfa|adjunt[oa]s?|ci-joint|pi[eè]ces? jointes?|anbei|im anhang|in allegato|em anexo)\b/i;
function forgotAttachment(text) {
    var lines = String(text || "").split("\n"), out = [];
    for (var i = 0; i < lines.length; i++) {
        var l = lines[i];
        if (/^\s*--\s*$/.test(l)) break;                         // the signature starts here
        if (/^\s*>/.test(l) || /^On .+ wrote:\s*$/.test(l) || /^-{5,} ?Forwarded/.test(l)) break;
        out.push(l);
    }
    var m = ATTACH_WORDS.exec(out.join("\n"));
    return m ? m[0] : "";
}
// addresses typed in a field: "Ada <ada@x.org>, bob@y.com; " -> ["ada@x.org", "bob@y.com"]
function addresses(s) {
    return String(s || "").split(/[,;]/).map(function (x) { var m = /<([^>]+)>/.exec(x); return (m ? m[1] : x).trim(); })
        .filter(function (x) { return x.length > 0; });
}
function badAddress(s) {
    var a = addresses(s);
    for (var i = 0; i < a.length; i++) if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(a[i]) && !/@localhost$/.test(a[i])) return a[i];
    return "";
}
// the last word being typed in an address field (for completion)
function lastWord(s) { var p = String(s || "").split(/[,;]/); return p[p.length - 1].trim(); }
function replaceLast(s, full) {
    var p = String(s || "").split(/[,;]/);
    p[p.length - 1] = " " + full;
    return p.join(",").replace(/^\s+/, "") + ", ";
}
// contacts that fit what is typed: name or address starts with it first, then contains it
function suggest(contacts, word, taken, limit) {
    var w = String(word || "").toLowerCase();
    if (w.length < 1) return [];
    var tk = {}, starts = [], has = [];
    (taken || []).forEach(function (a) { tk[a.toLowerCase()] = true; });
    for (var i = 0; i < contacts.length; i++) {
        var c = contacts[i], e = String(c.email || "").toLowerCase(), n = String(c.name || "").toLowerCase();
        if (tk[e]) continue;
        if (e.indexOf(w) === 0 || n.indexOf(w) === 0 || n.split(/\s+/).some(function (p) { return p.indexOf(w) === 0; })) starts.push(c);
        else if (w.length > 1 && (e.indexOf(w) >= 0 || n.indexOf(w) >= 0)) has.push(c);
        if (starts.length >= (limit || 6)) break;
    }
    return starts.concat(has).slice(0, limit || 6);
}

// ── mailto: links (RFC 6068) ───────────────────────────────────────────────────────────────────────────────────────
function mailto(url) {
    var s = String(url || "").replace(/^mailto:/i, ""), r = { to: "", cc: "", bcc: "", subject: "", body: "" };
    var qi = s.indexOf("?"), path = qi >= 0 ? s.substring(0, qi) : s, qs = qi >= 0 ? s.substring(qi + 1) : "";
    function dec(x) { try { return decodeURIComponent(x); } catch (e) { return x; } }
    r.to = dec(path);
    qs.split("&").forEach(function (kv) {
        if (!kv.length) return;
        var i = kv.indexOf("="), k = (i >= 0 ? kv.substring(0, i) : kv).toLowerCase(), v = dec(i >= 0 ? kv.substring(i + 1) : "");
        if (k === "to") r.to = r.to.length ? r.to + ", " + v : v;
        else if (k === "cc" || k === "bcc") r[k] = r[k].length ? r[k] + ", " + v : v;
        else if (k === "subject") r.subject = v;
        else if (k === "body") r.body = v.replace(/\r\n/g, "\n");
    });
    return r;
}

// ── identities: every From address on this computer ────────────────────────────────────────────────────────────────
function identities(accounts) {
    var out = [];
    (accounts || []).forEach(function (a) {
        out.push({ account: a.id, name: a.name || "", email: a.email, signature: a.signature || "", replyTo: "", primary: true });
        (a.identities || []).forEach(function (i) {
            out.push({ account: a.id, name: i.name || a.name || "", email: i.email, signature: i.signature || a.signature || "", replyTo: i.replyTo || "", primary: false });
        });
    });
    return out;
}
// the identity a reply should come from: the one the message was sent to
function identityFor(ids, accountId, toList) {
    var addrs = {};
    (toList || []).forEach(function (x) { addrs[String(x.email || "").toLowerCase()] = true; });
    for (var i = 0; i < ids.length; i++) if (ids[i].account === accountId && addrs[ids[i].email.toLowerCase()]) return ids[i];
    for (var j = 0; j < ids.length; j++) if (ids[j].account === accountId && ids[j].primary) return ids[j];
    return ids.length ? ids[0] : null;
}

// ── rich text ──────────────────────────────────────────────────────────────────────────────────────────────────────
function esc(s) { return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;"); }
function textToHtml(t) { return esc(t).replace(/\n/g, "<br>"); }
// the inline pictures still in the body (file paths) — only these travel with the message
function inlineImages(html) {
    var out = [], re = /<img[^>]*\ssrc="file:\/\/([^"]+)"/gi, m;
    while ((m = re.exec(String(html || ""))) !== null) { var p = decodeURIComponent(m[1]); if (out.indexOf(p) < 0) out.push(p); }
    return out;
}
// the words of the body that a person wrote (no quoted text), for the "empty?" check
function ownWords(text, signature) {
    var t = String(text || "");
    var sig = String(signature || "").trim();
    if (sig.length) t = t.replace(sig, "");
    return t.split("\n").filter(function (l) { return !/^\s*>/.test(l) && !/^\s*--\s*$/.test(l); }).join(" ").trim();
}
// file size in words
function size(n) { n = n || 0; return n < 1024 ? n + " B" : n < 1048576 ? Math.round(n / 1024) + " KB" : (n / 1048576).toFixed(1) + " MB"; }

// ── what the pictures of the mail are drawn from (T-0264): only the rows that are really there ───────────────────────
function dayStart(ms) { var d = new Date(ms); return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime(); }
// how far the day is, 0 .. 1, by the wall clock (a day of 23 or 25 hours still ends at 1)
function dayShare(ms) { var d = new Date(ms); return (d.getHours() * 3600 + d.getMinutes() * 60 + d.getSeconds()) / 86400; }
// today's messages: [{at: 0 .. 1, unread}], the unread ones last so that they lie on top
function dayMarks(rows, now) {
    var t0 = dayStart(now), out = [];
    (rows || []).forEach(function (m) { var t = (m.date || 0) * 1000; if (t >= t0 && t <= now) out.push({ at: dayShare(t), unread: !m.seen }); });
    return out.sort(function (a, b) { return (a.unread ? 1 : 0) - (b.unread ? 1 : 0); });
}
// messages per step of `days` days, oldest first, the running one last. It goes back only as far as the rows do (at most
// `most` steps): days before the oldest message that is here are not "no mail", they are not known.
function counts(rows, now, days, most) {
    var end = dayStart(now), old = end, list = [];
    (rows || []).forEach(function (m) { var t = (m.date || 0) * 1000; if (t > 0 && t <= now) { t = dayStart(t); list.push(t); old = Math.min(old, t); } });
    var step = function (t) { return Math.floor(Math.round((end - t) / 86400000) / days); };
    var n = Math.min(most, step(old) + 1), out = [];
    for (var i = 0; i < n; i++) out.push(0);
    list.forEach(function (t) { var k = step(t); if (k < n) out[n - 1 - k]++; });
    return out;
}
// people's messages of the last two weeks without an answer (the mailbox marks an answered one). Lists, no-reply senders and
// one's own letters do not wait for one. Of a conversation only the newest counts.
function waiting(rows, now, own) {
    var mine = {}, seen = {}, floor = now / 1000 - 14 * 86400;
    (own || []).forEach(function (e) { mine[String(e).toLowerCase()] = true; });
    return (rows || []).slice().sort(function (a, b) { return (b.date || 0) - (a.date || 0); }).filter(function (m) {
        var e = String((m.from || {}).email || "").toLowerCase(), k = (m.acct || "") + (m.thread || m.mid || m.uid);
        if (seen[k]) return false;
        seen[k] = true;
        return e.length > 0 && !mine[e] && !m.answered && !m.list && (m.date || 0) >= floor
            && !/^(no-?reply|do-?not-?reply|notifications?|newsletter|news|mailer-daemon|postmaster|updates?|alerts?|bounce)([+@._-]|$)/.test(e);
    });
}
// who the rows are from: [{name, email, n}], the busiest first
function senders(rows) {
    var by = {}, out = [];
    (rows || []).forEach(function (m) {
        var f = m.from || {}, e = String(f.email || "").toLowerCase();
        if (!e.length) return;
        if (!by[e]) { by[e] = { name: f.name || f.email, email: e, n: 0 }; out.push(by[e]); }
        by[e].n++;
    });
    return out.sort(function (a, b) { return b.n - a.n || (a.name < b.name ? -1 : 1); });
}
