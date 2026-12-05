.pragma library
// Nyxus Suxyn — PowerRule.js: the pure decisions behind the screen-off stage and the heat notice (Q-031, 2026-12-04).
// No QML, no I/O: Screensaver.qml and ThermalWatch.qml feed it readings and act on the answer, and
// tests/test_power_rule.js runs every rule with node.

// ── screen off ──────────────────────────────────────────────────────────────────────────────────────────────
// How long the computer sits idle before the panel goes dark. 0 = never. A hand-edited value under 15 s is
// raised to 15 (the screensaver's own floor) so a typo cannot make the screen go black between two keystrokes.
function displaySecs(onBattery, acSecs, batterySecs) {
    var v = Number(onBattery ? batterySecs : acSecs);
    if (!isFinite(v) || v <= 0)
        return 0;
    return Math.max(15, Math.round(v));
}

// The logind inhibitors that must keep the screen on: `systemd-inhibit --list --json=short` rows whose `what`
// names "idle" in block mode (the flyout's Keep awake takes exactly that: --what=idle:sleep). A "sleep" or
// "handle-power-key" inhibitor says nothing about the screen, and a "delay" one never blocks.
function idleBlockers(rows) {
    var out = [];
    if (!rows || typeof rows.length !== "number")
        return out;
    for (var i = 0; i < rows.length; ++i) {
        var r = rows[i];
        if (!r || typeof r !== "object")
            continue;
        var what = String(r.what || "").split(":");
        if (what.indexOf("idle") < 0 || String(r.mode || "") !== "block")
            continue;
        out.push({ who: String(r.who || r.comm || "?"), why: String(r.why || "") });
    }
    return out;
}

function parseInhibitors(text) {
    try {
        var v = JSON.parse(String(text || "").trim() || "[]");
        return idleBlockers(v);
    } catch (e) {
        return null;          // could not read: the caller says so (and does not treat it as a hold)
    }
}

// ── screen off and the lock (Q-031 r1, D5) ─────────────────────────────────────────────────────────────────────
// Order: screensaver → lock → screen off. When the idle lock is on, Screensaver.qml turns the panel off only
// after Hyprland confirms the lock, so a display time shorter than the lock time really means "right after the
// lock". These two give Settings the honest words for it. Seconds in, 0 = never.
function screenOffAt(displaySecs, lockSecs) {
    var d = Number(displaySecs), l = Number(lockSecs);
    if (!isFinite(d) || d <= 0)
        return 0;
    return (isFinite(l) && l > d) ? Math.round(l) : Math.round(d);
}
// True when the chosen display time comes before the lock, so the screen waits for the lock.
function waitsForLock(displaySecs, lockSecs) {
    var d = Number(displaySecs), l = Number(lockSecs);
    return isFinite(d) && d > 0 && isFinite(l) && l > 0 && d < l;
}

// ── keeping it awake (Settings ▸ Power) ────────────────────────────────────────────────────────────────────────
// power-usage-io.py `awake` rows ({who, why, what: [..], mode}). Only a BLOCK on idle, sleep or shutdown keeps
// the computer (or its screen) awake. A block on handle-power-key / handle-lid-switch / … only says which program
// answers that key (Nyxus's own power-button card holds one all session) and is listed apart, not as a warning.
var AWAKE_WHATS = ["idle", "sleep", "shutdown"];
function _holds(r) {
    var w = (r && typeof r.what === "object" && r.what !== null && typeof r.what.length === "number") ? r.what
          : String((r && r.what) || "").split(":");
    for (var i = 0; i < w.length; ++i)
        if (AWAKE_WHATS.indexOf(String(w[i])) >= 0)
            return true;
    return false;
}
function awakeHolders(rows) {
    var out = [];
    for (var i = 0; rows && i < rows.length; ++i)
        if (rows[i] && rows[i].mode === "block" && _holds(rows[i]))
            out.push(rows[i]);
    return out;
}
function keyHandlers(rows) {
    var out = [];
    for (var i = 0; rows && i < rows.length; ++i)
        if (rows[i] && rows[i].mode === "block" && !_holds(rows[i]) && out.indexOf(rows[i].who) < 0)
            out.push(rows[i].who);
    return out;
}

// ── heat ────────────────────────────────────────────────────────────────────────────────────────────────────
// The temperature at which this CPU starts slowing itself down. A sensor that publishes a critical point is
// trusted (minus 5 °C: firmware throttles before the trip point); otherwise the vendor's documented limit:
// AMD Tctl/Tdie 95 °C (Zen 4 mobile throttles at 95-100), Intel package 95 °C, anything else 90 °C.
function heatLimit(sensor, critC) {
    var c = Number(critC);
    if (isFinite(c) && c >= 60 && c <= 130)
        return Math.round(c - 5);
    var s = String(sensor || "");
    if (s === "k10temp" || s === "zenpower" || s === "coretemp")
        return 95;
    return 90;
}

// One sample in, the new state out. `st` = { hot: 0, cool: 0, armed: true, lastMs: 0 }. A notice needs two hot
// samples in a row (one spike is not throttling), comes at most once every 30 minutes, and re-arms only after
// two samples 10 °C under the limit, so a machine sitting at the edge does not toast on every sample.
// An Intel throttle counter that went up is proof on its own (`throttled`).
function heatStep(st, tempC, limitC, nowMs, throttled) {
    var s = { hot: st.hot | 0, cool: st.cool | 0, armed: st.armed !== false, lastMs: Number(st.lastMs) || 0, notify: false };
    var t = Number(tempC);
    var hotNow = throttled === true || (isFinite(t) && t >= limitC);
    if (hotNow) {
        s.hot += 1;
        s.cool = 0;
    } else {
        s.hot = 0;
        if (isFinite(t) && t < limitC - 10)
            s.cool += 1;
    }
    if (!s.armed && s.cool >= 2)
        s.armed = true;
    if (s.armed && s.hot >= 2 && (s.lastMs === 0 || nowMs - s.lastMs >= 30 * 60 * 1000)) {
        s.notify = true;
        s.armed = false;
        s.lastMs = nowMs;
    }
    return s;
}
