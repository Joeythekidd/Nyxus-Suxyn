pragma Singleton
// Nyxus Suxyn — the reminder store. ONE object, read by everything.
//
// WIP-103/WIP-108. The owner: "if you have a reminder it will show on that
// calendar ... same with the clock, timers etc ... so everything is tied
// together and connects as one and works together."
//
// That sentence is an architectural constraint, not a feature request. The
// tempting build is a calendar that owns reminders and a clock that owns
// alarms, and then the two drift: a reminder made in one is invisible in the
// other, "tomorrow 9am" means two different things depending on which surface
// you asked, and every new surface adds another copy of the same fact. This
// repo has already paid for that shape twice at the file level — the dual-tree
// config drift that gate 13pv exists to catch is the same bug in another
// register.
//
// So: one store. The calendar renders it, the clock renders it, notifications
// fire from it, and anything added later reads it rather than growing its own.
//
// APPS STEP 2/3 (2026-11-21). This is now also the ONLY alarm and timer
// store. Clock used to keep alarms in clock.json and fire them from a 200 ms
// checker that only ran while the Clock window was open, so a closed window
// meant a missed alarm. A singleton lives as long as the shell, so alarms,
// timers and reminders all fire from here whether any window is open or not.
// Old clock.json alarms are migrated once by `clock-io.py migrate`.
//
// PERSISTENCE. Written to ~/.local/state/nyxus/reminders.json, not to
// .config: this is state the machine produces, not configuration a person
// hand-edits, and XDG is explicit about the difference. nyxus_remstore.py is
// the only one that reads and writes it (see "persistence" below).
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: store

    // Each entry:
    //   id, ts (epoch ms), text, done, kind, recur, lastFired           (original)
    //   days[]    weekday set for alarms, Mon=0 .. Sun=6, [] = not used
    //   sound     nyxus-sound event stem, "" = default for the kind
    //   snoozeTs  epoch ms of a pending snooze re-fire, 0 = none
    //   created   epoch ms the item was made (stops a back-dated item firing)
    //   ref       id of the Calendar event this item is the alert for, "" = none
    //   since     epoch ms from which this time counts: made, moved or switched on again. What an alarm would have
    //             rung for before that was not missed (see _missed)
    // kind:  reminder | alarm | event | timer          (default reminder)
    // recur: none | daily | weekly | monthly | yearly   (default none)
    //   weekly with days[] fires on each listed weekday; without days[] it
    //   repeats on the weekday of `ts`. monthly/yearly clamp short months
    //   (31st -> 30th/28th, 29 Feb -> 28 Feb) and always count from `ts`, so
    //   a clamp in February does not drag March along with it.
    // `ts` is absolute epoch milliseconds, never a Y-M-D string. A string
    // would have to carry a timezone to be unambiguous, and the owner also
    // wants the time zone to be changeable (WIP-103), which would then
    // silently re-interpret every reminder already stored.
    // kind "timer" is a countdown: ts is its end. It is stored (so a timer
    // survives a shell restart) but never shown as a reminder or on the
    // calendar, and it is removed when it fires.
    //   `lastFired` is the OCCURRENCE time last fired (older builds stored the
    //   wall-clock moment; both read the same way, see _fireDue).
    property var items: []

    // Fired and not yet dismissed/snoozed: [{id, kind, text, sound, at}].
    // In memory only. The Clock window shows these with Snooze/Dismiss, and
    // `qs ipc call reminders snooze 10` reaches the same list headless.
    property var ringing: []

    // Set for the instant Sys.announce runs for an alarm or timer, so the toast
    // layer (Toasts.qml) can tell which store item the card it is about to
    // build belongs to and add Snooze 5 / Snooze 10 / Dismiss. announce()
    // emits synchronously, so there is nothing to race; it is cleared right
    // after. {id, summary, body} or null.
    property var pendingToast: null

    readonly property string dir:  (Quickshell.env("XDG_STATE_HOME")
                                    || (Quickshell.env("HOME") + "/.local/state")) + "/nyxus"
    readonly property string path: store.dir + "/reminders.json"
    // One-time clock.json -> this store migration helper (idempotent, backs up).
    // Overridable so a scratch harness can point at its own copy.
    property string migrateScript: ""
    property bool migrated: false

    // How late a missed item may still fire (shell was down, machine asleep).
    readonly property int graceMs: 600000
    // Cap on the sleep between wake-ups. Qt timers do not count suspended
    // time, so a long single sleep would make an alarm late by the whole
    // suspend; a minute bounds that, and the timer only runs at all while
    // something is still waiting to fire.
    readonly property int heartbeatMs: 60000

    // Sound stems from the installed theme (/usr/share/sounds/nyxus/stereo),
    // played through Sys.playSound -> `nyxus-sound`. "" = the kind's default.
    readonly property var soundChoices: ["", "alert", "alarm-clock-elapsed", "bell", "bell-terminal",
        "complete", "notification", "message", "message-new-instant", "ui-arrive",
        "ui-notify", "window-attention"]

    signal changed()
    // A reminder/alarm/timer just went off (whether or not DND hid the toast).
    signal fired(var item)

    // ── reading ──────────────────────────────────────────────────────
    // Local Y-M-D, deliberately. A reminder belongs to the day the person is
    // living in, so bucketing by UTC would move an 11pm reminder to tomorrow
    // for anyone west of Greenwich.
    function dayKey(d) {
        return d.getFullYear() + "-" + (d.getMonth() + 1) + "-" + d.getDate();
    }

    function _createdOf(it) {
        if (it.created)
            return it.created;
        var m = String(it.id || "").match(/^(\d{12,})-/);
        return m ? parseInt(m[1], 10) : 0;
    }

    function _norm(it) {
        if (!it) return null;
        var days = [];
        if (Array.isArray(it.days))
            for (var i = 0; i < it.days.length; i++)
                if (it.days[i] >= 0 && it.days[i] <= 6) days.push(it.days[i]);
        return {
            id: it.id,
            ts: it.ts,
            text: it.text,
            done: !!it.done,
            kind: it.kind || "reminder",
            recur: it.recur || "none",
            lastFired: it.lastFired || 0,
            days: days,
            sound: it.sound || "",
            snoozeTs: it.snoozeTs || 0,
            created: it.created || store._createdOf(it),
            since: it.since || 0,
            ref: it.ref || "",
            // Phase 10 (Clock rebuild), timers only: `dur` = the whole length in ms (progress, Restart);
            // `left` = ms remaining while PAUSED. A paused timer is `done` (so nothing fires it) with `left` > 0.
            dur: it.dur || 0,
            left: it.left || 0
        };
    }

    function _dayStart(y, m, d) {
        return new Date(y, m, d).getTime();
    }

    // The wall-clock time of `t` placed on the given local date. Going via
    // the Date constructor (not t + n*86400000) keeps "07:00" at 07:00 across
    // a daylight-saving change.
    function _atDate(t, y, m, d) {
        var s = new Date(t);
        return new Date(y, m, d, s.getHours(), s.getMinutes(), s.getSeconds(), s.getMilliseconds()).getTime();
    }

    function _shiftMonths(t, months) {
        var s = new Date(t);
        var total = s.getFullYear() * 12 + s.getMonth() + months;
        var y = Math.floor(total / 12);
        var m = total - y * 12;
        var dim = new Date(y, m + 1, 0).getDate();
        return new Date(y, m, Math.min(s.getDate(), dim), s.getHours(), s.getMinutes(),
                        s.getSeconds(), s.getMilliseconds()).getTime();
    }

    // First occurrence of a RECURRING item at or after `bound`, or -1.
    function _recurAtOrAfter(it, bound) {
        var t = it.ts;
        var recur = it.recur;
        if (t >= bound)
            return t;
        var b = new Date(bound);
        if (recur === "daily") {
            for (var i = 0; i < 3; i++) {
                var c = store._atDate(t, b.getFullYear(), b.getMonth(), b.getDate() + i);
                if (c >= bound) return c;
            }
            return -1;
        }
        if (recur === "weekly") {
            var days = it.days || [];
            var wd0 = (new Date(t).getDay() + 6) % 7;
            for (var j = 0; j < 8; j++) {
                var dd = new Date(b.getFullYear(), b.getMonth(), b.getDate() + j);
                var wd = (dd.getDay() + 6) % 7;
                var ok = days.length ? days.indexOf(wd) >= 0 : wd === wd0;
                if (!ok) continue;
                var cw = store._atDate(t, dd.getFullYear(), dd.getMonth(), dd.getDate());
                if (cw >= bound && cw >= t) return cw;
            }
            return -1;
        }
        if (recur === "monthly" || recur === "yearly") {
            var step = recur === "yearly" ? 12 : 1;
            var s = new Date(t);
            var diff = (b.getFullYear() * 12 + b.getMonth()) - (s.getFullYear() * 12 + s.getMonth());
            var n0 = Math.max(0, Math.floor(diff / step) - 1);
            for (var k = n0; k < n0 + 4; k++) {
                var cm = store._shiftMonths(t, k * step);
                if (cm >= bound) return cm;
            }
            return -1;
        }
        return -1;
    }

    // First occurrence at or after `bound` for any item; -1 when none left.
    function _occ(it, bound) {
        if (!it || !it.ts) return -1;
        var recur = it.recur || "none";
        if (recur === "none")
            return it.ts >= bound ? it.ts : -1;
        return store._recurAtOrAfter(it, bound);
    }

    function occursOnDay(it, y, m, d) {
        if (!it || it.kind === "timer") return false;
        var day0 = store._dayStart(y, m, d);
        var day1 = store._dayStart(y, m, d + 1);
        var o = store._occ(it, day0);
        return o >= 0 && o < day1;
    }

    // Kept for existing callers: the next occurrence on or after (now - 2 min),
    // or `ts` itself when a one-off is already past.
    function nextOccurrence(it, now) {
        if (!it) return 0;
        var recur = it.recur || "none";
        if (recur === "none" || !recur)
            return it.ts;
        var o = store._recurAtOrAfter(it, now - 120000);
        return o < 0 ? it.ts : o;
    }

    function forDay(y, m, d) {
        var out = [];
        for (var i = 0; i < store.items.length; i++) {
            var it = store.items[i];
            if (!it) continue;
            // A repeating alarm is a schedule, not a dated entry: listing
            // "Wake up" on every day of the calendar would drown it.
            if (it.kind === "alarm" && it.recur !== "none") continue;
            if (store.occursOnDay(it, y, m, d)) out.push(it);
        }
        out.sort(function (a, b) { return a.ts - b.ts; });
        return out;
    }

    function countForDay(y, m, d) { return store.forDay(y, m, d).length; }

    // The next few things coming up, for the clock surface and the flyout.
    function upcoming(limit) {
        var now = Date.now();
        var out = [];
        for (var i = 0; i < store.items.length; i++) {
            var it = store.items[i];
            if (!it || it.done || it.kind === "timer") continue;
            var nxt = store.nextOccurrence(it, now);
            if (it.snoozeTs && it.snoozeTs > now && (nxt < now || it.snoozeTs < nxt))
                nxt = it.snoozeTs;
            if (nxt >= now)
                out.push({
                    id: it.id, ts: nxt, text: it.text, done: it.done,
                    kind: it.kind || "reminder", recur: it.recur || "none",
                    lastFired: it.lastFired || 0, days: it.days || [],
                    sound: it.sound || "", ref: it.ref || ""
                });
        }
        out.sort(function (a, b) { return a.ts - b.ts; });
        return out.slice(0, limit || 5);
    }

    function get(id) {
        for (var i = 0; i < store.items.length; i++)
            if (store.items[i] && store.items[i].id === id) return store.items[i];
        return null;
    }

    function byRef(ref) {
        var out = [];
        if (!ref) return out;
        for (var i = 0; i < store.items.length; i++)
            if (store.items[i] && store.items[i].ref === ref) out.push(store.items[i]);
        return out;
    }

    // Alarms in the order the Clock page lists them: by time of day.
    function alarmList() {
        var out = [];
        for (var i = 0; i < store.items.length; i++) {
            var it = store.items[i];
            if (it && it.kind === "alarm") out.push(it);
        }
        out.sort(function (a, b) {
            var da = new Date(a.ts), db = new Date(b.ts);
            return (da.getHours() * 60 + da.getMinutes()) - (db.getHours() * 60 + db.getMinutes());
        });
        return out;
    }

    // RUNNING timers, soonest first (what the bar clock and the widget show). `withPaused` adds the
    // paused ones (Phase 10: the Clock window lists both), after the running ones.
    function timerList(withPaused) {
        var out = [], paused = [];
        for (var i = 0; i < store.items.length; i++) {
            var it = store.items[i];
            if (!it || it.kind !== "timer") continue;
            if (it.done) { if (withPaused) paused.push(it); }
            else out.push(it);
        }
        out.sort(function (a, b) { return a.ts - b.ts; });
        return out.concat(paused);
    }

    // ── writing ──────────────────────────────────────────────────────
    function _newId() {
        return String(Date.now()) + "-" + Math.floor(Math.random() * 1e6);
    }

    // `extra` is optional: { id, days, sound, ref, done }. The 4-argument form
    // every older caller uses is unchanged.
    function add(ts, text, kind, recur, extra) {
        if (!text || !String(text).trim()) return null;
        var x = extra || {};
        var it = store._norm({
            id: x.id || store._newId(),
            ts: ts,
            text: String(text).trim(),
            done: !!x.done,
            kind: kind || "reminder",
            recur: recur || "none",
            lastFired: 0,
            days: x.days,
            sound: x.sound,
            ref: x.ref,
            dur: x.dur,
            left: x.left,
            created: Date.now(),
            since: Date.now()
        });
        var next = store.items.slice();
        next.push(it);
        store.items = next;          // assign, never mutate: QML tracks the
        store.persist();             // property, not the array's contents
        return it;
    }

    // Change fields of one item. Moving the time (`ts`) or recurrence re-arms
    // it, so an edited reminder that was already past fires at its new time.
    function update(id, patch) {
        var hit = false;
        var next = [];
        for (var i = 0; i < store.items.length; i++) {
            var it = store._norm(store.items[i]);
            if (!it) continue;
            if (it.id === id) {
                hit = true;
                var moved = false;
                for (var k in patch) {
                    if (k === "id" || k === "created") continue;
                    if (k === "ts" || k === "recur" || k === "days") moved = true;
                    it[k] = patch[k];
                }
                if (moved) {
                    it.lastFired = 0;
                    it.snoozeTs = 0;
                }
                if (moved || patch.done === false)
                    it.since = Date.now();
                it = store._norm(it);
            }
            next.push(it);
        }
        if (!hit) return false;
        store.items = next;
        store.persist();
        return true;
    }

    function remove(id) {
        var next = [];
        for (var i = 0; i < store.items.length; i++)
            if (store.items[i] && store.items[i].id !== id) next.push(store.items[i]);
        store.items = next;
        store._unring(id);
        store.persist();
    }

    // Drop every alert linked to one Calendar event (event deleted/edited).
    function removeByRef(ref) {
        if (!ref) return;
        var next = [];
        for (var i = 0; i < store.items.length; i++)
            if (store.items[i] && store.items[i].ref !== ref) next.push(store.items[i]);
        store.items = next;
        store.persist();
    }

    function toggleDone(id) {
        var next = [];
        for (var i = 0; i < store.items.length; i++) {
            var it = store._norm(store.items[i]);
            if (!it) continue;
            if (it.id === id) {
                it.done = !it.done;
                if (!it.done) it.since = Date.now();
            }
            next.push(it);
        }
        store.items = next;
        store.persist();
    }

    // Snooze one item by N minutes (5 and 10 are what the UI offers).
    // A one-off simply moves; a repeating item keeps its schedule and gets a
    // one-time extra firing (snoozeTs), so snoozing Monday's alarm does not
    // shift every Monday after it.
    function snooze(id, minutes) {
        var mins = minutes > 0 ? minutes : 5;
        var next = [];
        var now = Date.now();
        var hit = false;
        for (var i = 0; i < store.items.length; i++) {
            var it = store._norm(store.items[i]);
            if (!it) continue;
            if (it.id === id) {
                hit = true;
                if (it.recur === "none" || it.kind === "timer") {
                    var base = it.ts < now ? now : it.ts;
                    it.ts = base + mins * 60000;
                    it.lastFired = 0;
                    it.since = now;
                } else {
                    it.snoozeTs = now + mins * 60000;
                }
                it.done = false;
            }
            next.push(it);
        }
        // A timer is removed from the store when it fires, so "snooze" on its
        // toast/ringing row starts a fresh countdown with the same label.
        if (!hit) {
            for (var r = 0; r < store.ringing.length; r++) {
                if (store.ringing[r].id === id && store.ringing[r].kind === "timer") {
                    var t = store._norm({ id: store._newId(), ts: now + mins * 60000,
                        text: store.ringing[r].text, kind: "timer", recur: "none", created: now, since: now });
                    next.push(t);
                    break;
                }
            }
        }
        store.items = next;
        store._unring(id);
        store.persist();
    }

    function dismiss(id) {
        store._unring(id);
    }

    // For the keybinding / IPC path: act on everything currently ringing.
    function snoozeRinging(minutes) {
        var ids = [];
        for (var i = 0; i < store.ringing.length; i++) ids.push(store.ringing[i].id);
        for (var j = 0; j < ids.length; j++) store.snooze(ids[j], minutes);
        return ids.length;
    }

    function dismissRinging() {
        var n = store.ringing.length;
        store.ringing = [];
        return n;
    }

    function startTimer(seconds, label, extra) {
        var sec = seconds > 0 ? Math.round(seconds) : 60;
        var x = extra || {};
        return store.add(Date.now() + sec * 1000, (label && String(label).trim()) ? label : qsTr("Timer"),
                         "timer", "none", { dur: sec * 1000, sound: x.sound || "" });
    }

    function cancelTimer(id) { store.remove(id); }

    // ── Phase 10: timers you can pause, resume, extend and restart ─────────
    function _timer(id) { var it = store.get(id); return it && it.kind === "timer" ? it : null; }
    function pauseTimer(id) {
        var it = store._timer(id);
        if (!it || it.done) return false;
        return store.update(id, { done: true, left: Math.max(1000, it.ts - Date.now()) });
    }
    function resumeTimer(id) {
        var it = store._timer(id);
        if (!it || !it.done) return false;
        return store.update(id, { done: false, ts: Date.now() + Math.max(1000, it.left || 0), left: 0 });
    }
    // add (or with a negative number take away) time; a paused timer keeps its pause
    function addTimerTime(id, seconds) {
        var it = store._timer(id);
        if (!it) return false;
        var ms = Math.round(seconds * 1000);
        if (it.done)
            return store.update(id, { left: Math.max(1000, (it.left || 0) + ms), dur: Math.max(1000, (it.dur || it.left || 0) + ms) });
        var end = Math.max(Date.now() + 1000, it.ts + ms);
        return store.update(id, { ts: end, dur: Math.max(1000, (it.dur || (it.ts - store._createdOf(it))) + ms) });
    }
    function restartTimer(id) {
        var it = store._timer(id);
        if (!it) return false;
        var d = it.dur > 0 ? it.dur : Math.max(60000, it.ts - store._createdOf(it));
        return store.update(id, { done: false, left: 0, ts: Date.now() + d, dur: d });
    }
    function renameTimer(id, label) {
        var s = String(label || "").trim();
        return s.length ? store.update(id, { text: s }) : false;
    }

    function _unring(id) {
        var keep = [];
        for (var i = 0; i < store.ringing.length; i++)
            if (store.ringing[i].id !== id) keep.push(store.ringing[i]);
        if (keep.length !== store.ringing.length)
            store.ringing = keep;
    }

    // ── firing ───────────────────────────────────────────────────────
    // `missedAt`: the time it should have rung at, when that is longer ago than the grace (see _missed).
    function _fire(it, missedAt) {
        // A timer the Focus session owns ("_silent", ClockApp.startPhase) makes no toast, banner or sound of its own:
        // the Clock app hears `fired` and says the phase change itself (chime through Do Not Disturb, one short toast).
        if (it.kind === "timer" && it.sound === "_silent") { store.fired(it); return; }
        var alarmish = it.kind === "alarm" || it.kind === "timer";
        var label = it.kind === "alarm" ? qsTr("Alarm")
                  : (it.kind === "timer" ? qsTr("Timer")
                  : (it.kind === "event" ? qsTr("Appointment") : qsTr("Reminder")));
        if (missedAt > 0) {
            var when = Qt.formatTime(new Date(missedAt), Prefs.timeFmt);
            label = it.kind === "timer" ? qsTr("Timer ended at %1").arg(when) : qsTr("Missed alarm at %1").arg(when);
        }
        var body = (it.kind === "timer" && it.text === qsTr("Timer")) ? qsTr("Time's up.") : it.text;
        var snd = it.sound ? it.sound : (alarmish ? "alert" : "notification");
        // One door: Sys.announce applies Do Not Disturb and Quiet Hours to reminders and appointments. An alarm or a
        // timer is shown and rings whatever is switched off, until it is answered (Sys.ringAlarm, audit F5).
        store.pendingToast = alarmish ? { id: it.id, summary: label, body: body } : null;
        Sys.announce(label, body, "Nyxus", snd, false, alarmish);
        store.pendingToast = null;
        if (alarmish || it.kind === "reminder" || it.kind === "event") {
            var r = [];
            for (var i = 0; i < store.ringing.length; i++)
                if (store.ringing[i].id !== it.id) r.push(store.ringing[i]);
            r.push({ id: it.id, kind: it.kind, text: body, sound: snd, at: missedAt > 0 ? missedAt : Date.now() });
            store.ringing = r.slice(-8);
        }
        store.fired(it);
    }

    // The last time an alarm or timer should have rung while nothing could ring (asleep, switched off), longer ago than
    // the grace and within a day; else -1. It rings late and says so: until 2026-12-22 it was dropped without a word.
    function _missed(it, now) {
        if ((it.kind !== "alarm" && it.kind !== "timer") || it.sound === "_silent" || !it.since) return -1;
        var from = Math.max(it.since, now - 86400000, it.lastFired ? it.lastFired + 20000 : 0), last = -1;
        for (var i = 0; i < 4; i++) {
            var o = store._occ(it, from);
            if (o < 0 || o >= now - store.graceMs) break;
            last = o;
            from = o + 1000;
        }
        return last;
    }

    // The earliest wall-clock moment anything is waiting to fire, or -1.
    function _nextWake(now) {
        var best = -1;
        for (var i = 0; i < store.items.length; i++) {
            var it = store.items[i];
            if (!it || it.done) continue;
            var c = [];
            if (it.snoozeTs > 0) c.push(it.snoozeTs);
            if (store._missed(it, now) >= 0) c.push(now);
            var bound = Math.max(now - store.graceMs, it.lastFired ? it.lastFired + 20000 : 0);
            var o = store._occ(it, bound);
            if (o >= 0) c.push(o);
            for (var j = 0; j < c.length; j++)
                if (best < 0 || c[j] < best) best = c[j];
        }
        return best;
    }

    function _fireDue() {
        var now = Date.now();
        var next = [];
        var dirty = false;
        for (var i = 0; i < store.items.length; i++) {
            var it = store._norm(store.items[i]);
            if (!it) { dirty = true; continue; }
            if (it.done) { next.push(it); continue; }
            if (it.snoozeTs > 0 && it.snoozeTs <= now + 500) {
                store._fire(it);
                it.snoozeTs = 0;
                dirty = true;
            }
            var missed = store._missed(it, now);
            if (missed >= 0) {
                store._fire(it, missed);
                dirty = true;
                if (it.kind === "timer") continue;
                it.lastFired = missed;
            }
            var bound = Math.max(now - store.graceMs, it.lastFired ? it.lastFired + 20000 : 0);
            var occ = store._occ(it, bound);
            if (occ >= 0 && occ <= now + 500) {
                // An item created AFTER its own time (back-dated) has nothing
                // to catch up on; only a genuinely missed one fires late.
                var backdated = occ < now - 120000 && it.created > occ;
                if (!backdated)
                    store._fire(it);
                if (it.kind === "timer") {
                    dirty = true;
                    continue;            // a timer is spent once it has gone off
                }
                it.lastFired = occ;
                dirty = true;
            }
            next.push(it);
        }
        if (dirty) {
            store.items = next;
            store.persist();
        }
        store._arm();
    }

    // proc-isolation: one process nags. The lock and app processes load this store too and would ring twice.
    readonly property bool owner: !Quickshell.env("NYXUS_SHELL_ROLE")
    function _arm() {
        if (!store.owner) return;
        var now = Date.now();
        var w = store._nextWake(now);
        if (w < 0) {
            wake.stop();
            return;
        }
        wake.interval = Math.max(250, Math.min(w - now + 50, store.heartbeatMs));
        wake.restart();
    }

    onItemsChanged: store._arm()

    // ── persistence (T-0148) ─────────────────────────────────────────
    // The list in memory decides: it is shown and rings from here, and the file follows. nyxus_remstore.py is the only
    // one that looks at the file: `sync` hands it the list and what was changed since the file was last known, and gets
    // back what is in it now. It never saves over what it could not read, sets a damaged file aside and tells what it did.
    property var _base: null            // {id: entry as text}, as the file has it; null until it has been read
    property bool _again: false         // asked for while a sync was running
    property var _stamps: []            // which versions of the file and its backup are known here
    property var _said: []              // damaged files the person was told of; the helper forgets them when it hears so
    property bool _failed: false        // the last sync did not get through: tried again until it does
    property string _told: ""           // what the person was told about that: "" | "read" | "save"

    function persist() {
        store.changed();
        store._sync();
    }
    function _sync() {
        if (io.running) store._again = true;        // a change that lands while one is on its way is never dropped
        else io.running = true;
    }
    function _index(list) {
        var out = {};
        for (var i = 0; i < list.length; i++) if (list[i]) out[list[i].id] = JSON.stringify(store._norm(list[i]));
        return out;
    }
    // what stands here and is not in the file yet
    function _pending() {
        var was = store._base || {}, now = store._index(store.items);
        return { changed: Object.keys(now).filter(function (id) { return now[id] !== was[id]; }),
                 gone: Object.keys(was).filter(function (id) { return now[id] === undefined; }) };
    }
    // What is in the file now. What was changed here since it was asked for stays on top of it.
    function _take(list) {
        var p = store._pending(), mine = {}, there = [], next = [], i;
        for (i = 0; i < store.items.length; i++) if (store.items[i]) mine[store.items[i].id] = store.items[i];
        for (i = 0; i < list.length; i++) {
            var n = store._norm(list[i]), m = mine[n.id];
            if (!n.since) n.since = m && m.since ? m.since : Date.now();    // stored before 2026-12-22: nothing older counts as missed
            there.push(n);
            if (p.gone.indexOf(n.id) >= 0) continue;
            if (m && p.changed.indexOf(n.id) >= 0) n = m;
            else if (m && m.ts === n.ts && m.lastFired > n.lastFired) n = Object.assign({}, n, { lastFired: m.lastFired });    // an older copy came back: it has rung
            next.push(n);
        }
        store._base = store._index(there);
        for (i = 0; i < p.changed.length; i++)
            if (!store._base[p.changed[i]]) next.push(mine[p.changed[i]]);
        if (JSON.stringify(next) !== JSON.stringify(store.items)) {
            store.items = next;
            store.changed();
        }
    }
    function _answered(j) {
        var first = store._base === null, p;
        var news = (j.tell || []).filter(function (n) { return store._said.indexOf(n) < 0; });
        if (j.note && news.length)
            Sys.announce(j.kept ? qsTr("Some reminders could not be used") : qsTr("Reminders file was damaged"), j.note, "Nyxus", "alert", true, false);
        if (j.ok) {
            store._failed = false;
            store._told = "";
            store._stamps = j.stamps || [];
            store._said = store._said.filter(function (n) { return io.told.indexOf(n) < 0; });
            store._base = io.sent;
            if (j.items) store._take(j.items);
            p = store._pending();
            if (p.changed.length || p.gone.length || news.length) store._again = true;
        } else {
            store._failed = true;
            p = store._pending();
            var why = j.why || qsTr("the reminders helper gave no answer"), unread = j.unread !== false;
            // Each once, until it works again: at the start that the list is not there, later that a change is not saved.
            if (p.changed.length || p.gone.length || j.whole === true) {
                if (store._told !== "save")
                    Sys.announce(qsTr("Reminders could not be saved"),
                                 unread ? qsTr("%1 can not be read (%2), so it was left as it is. What you changed is not saved yet; it is saved as soon as the file can be read again.").arg(store.path).arg(why)
                                        : qsTr("What you changed in Reminders is not on the disk yet (%1). It is tried again until it is.").arg(why),
                                 "Nyxus", "alert", true, false);
                store._told = "save";
            } else if (first && store._told === "" && store.owner) {
                store._told = "read";
                Sys.announce(qsTr("Reminders could not be loaded"),
                             qsTr("%1 can not be read (%2), so it was left as it is. The reminders, alarms and timers in it do not ring until it can be read again. What you add now is kept, and saved then.").arg(store.path).arg(why),
                             "Nyxus", "alert", true, false);
            }
        }
        store._said = store._said.concat(news);
        if (!store.migrated && store.owner) {
            store.migrated = true;
            migrator.running = true;
        }
    }

    // The JSON goes in on stdin, not in the environment (an env string over ~128 KB would make exec fail once enough
    // reminders exist). The helper gives up by itself after 10 s.
    Process {
        id: io
        property var sent: ({})
        property var told: []
        property var answer: ({})       // the last whole line: what is known of a damaged file comes before it is repaired
        command: ["python3", store.migrateScript.replace(/clock-io\.py$/, "nyxus_remstore.py"), "sync"]
        stdinEnabled: true
        stdout: SplitParser { onRead: function (line) { try { io.answer = JSON.parse(line) || {}; } catch (e) { } } }
        onStarted: {
            var p = store._pending();
            io.sent = store._index(store.items);
            io.told = store._said;
            io.write(JSON.stringify({ items: store.items, changed: p.changed, gone: p.gone, held: store._base !== null,
                                      stamps: store._stamps, told: io.told, quiet: !store.owner, early: true }));
            io.stdinEnabled = false;
        }
        onRunningChanged: {
            if (io.running) return;
            var j = io.answer;
            io.answer = {};
            io.stdinEnabled = true;
            store._answered(j);
            if (store._again) {
                store._again = false;
                io.running = true;
            }
        }
    }
    Timer {     // a disk that hangs so hard that even that limit does not help
        interval: 20000
        running: io.running
        onTriggered: { io.signal(9); store._answered(io.answer); }
    }
    Timer { interval: 30000; repeat: true; running: store._failed; onTriggered: store._sync() }

    // Only tells that the file changed (another window, the Calendar's helper, a backup put back); nothing is read here.
    FileView {
        id: watcher
        path: store._base !== null || store._failed ? store.path : ""      // the folder is there after the first sync
        preload: false
        printErrors: false
        watchChanges: true
        onFileChanged: store._sync()
    }

    // One-time import of the old clock.json alarms (and anything else the
    // helper migrates later). Idempotent and backed up by the helper itself,
    // so running it on every start costs one short process and changes nothing
    // once done. Not a poll.
    Process {
        id: migrator
        command: ["python3", store.migrateScript, "migrate"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.note)
                        Sys.announce(qsTr("Some old alarms could not be used"), j.note, "Nyxus", "alert", true, false);
                    if (j.migrated > 0)
                        store._sync();
                } catch (e) { }
                // then the Calendar half: stable ids + linking the old
                // quick-add twins (same idempotent, backed-up contract)
                calMigrator.running = true;
            }
        }
    }
    Process {
        id: calMigrator
        command: ["python3", store.migrateScript.replace(/clock-io\.py$/, "calendar-io.py"), "migrate"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.linked > 0)
                        store._sync();
                } catch (e) { }
            }
        }
    }

    Component.onCompleted: {
        if (!store.migrateScript.length)
            store.migrateScript = Quickshell.shellPath("clock-io.py");
        store._sync();          // the migrations follow when the list is there
        store._arm();
    }

    // Single wake-up for the next due item (see _arm). Replaces the old fixed
    // 15 s tick: exact when something is close, a 60 s heartbeat otherwise,
    // and stopped when nothing is waiting.
    Timer {
        id: wake
        repeat: false
        onTriggered: store._fireDue()
    }

    // Waking up: look at once, not at the next heartbeat. Only while something waits to ring; if this ever stops, the
    // heartbeat still finds it within a minute.
    Process {
        id: sleepWatch
        running: store.owner && store.items.some(function (it) { return it && !it.done; })
        command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1"]
        stdout: SplitParser {
            onRead: function (line) {
                if (/PrepareForSleep\s*\(\s*false/.test(String(line))) store._fireDue();
            }
        }
    }

    IpcHandler {
        target: "reminders"
        function snooze(minutes: int): string {
            return "snoozed " + store.snoozeRinging(minutes > 0 ? minutes : 5);
        }
        function dismiss(): string { return "dismissed " + store.dismissRinging(); }
        function ringing(): string { return String(store.ringing.length); }
        // Hey Nyxus (nyxus-voiced) sets these; it says "set" only when the answer is "ok". `at` is epoch seconds.
        function timer(seconds: int): string {
            return seconds >= 1 && seconds <= 86400 && store.startTimer(seconds) ? "ok" : "not set";
        }
        function alarm(at: int): string {
            return at * 1000 > Date.now() && store.add(at * 1000, qsTr("Alarm"), "alarm") ? "ok" : "not set";
        }
    }
}
