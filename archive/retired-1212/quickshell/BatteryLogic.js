.pragma library
// BatteryLogic.js — the battery-warning thresholds and the crossing rules (pure: no QML, no I/O). Q-008.
//
// ONE TRUTH for the three numbers: low 15 %, critical 5 %, action 3 %. They match
// /etc/UPower/UPower.conf (PercentageLow / PercentageCritical / PercentageAction), which is what
// actually acts at 3 %. BatteryWatch.qml (the toasts) and SetPagePower.qml (the facts) read them from
// here; nothing else in the shell may carry its own copy.
//
// Rules: a level fires once per crossing. It re-arms only after the charge has climbed `rearm` points
// back above it (so hovering on the edge never repeats) or when the charger goes in (plugging in clears
// the warning). The first reading announces nothing (the state the machine was already in).

var LOW = 15;
var CRITICAL = 5;
var ACTION = 3;
var REARM = 5;

function newState() {
    return { primed: false, lowArmed: true, criticalArmed: true, lastCharging: false };
}

// What UPower will REALLY do at ACTION. `upowerText` is the output of `upower -d` (read once): its
// "critical-action:" line is UPower's own resolved answer (config file + UPower.conf.d drop-ins + the
// fallback HybridSleep -> Hibernate -> PowerOff when logind says it is unavailable + Auto). Returns the
// bare word ("" when absent).
function parseCriticalAction(upowerText) {
    var m = /^\s*critical-action:\s*([A-Za-z-]+)\s*$/m.exec(String(upowerText || ""));
    return m ? m[1] : "";
}

// The action in words a person uses. Only the two that write memory to disk say "saved"; sleep and
// shut-down never promise it, and an unknown answer promises nothing.
function actionPhrase(act) {
    switch (String(act).toLowerCase()) {
    case "hybridsleep":
    case "hybrid-sleep": return "save your session to disk and go to sleep";
    case "hibernate":    return "save your session to disk and switch off";
    case "poweroff":
    case "power-off":    return "shut down (unsaved work is lost)";
    case "sleep":
    case "suspend":
    case "suspendthenhibernate": return "go to sleep (unsaved work is lost if the battery runs out)";
    case "ignore":       return "do nothing, so the battery will run flat";
    default:             return "go to sleep or shut down";
    }
}

function criticalBody(pct, act) {
    return pct + "% left — at " + ACTION + "% this computer will " + actionPhrase(act)
         + " by itself. Save your work and plug in now";
}

// One reading in. Returns { state, events:[ {kind, pct} ] }; kind is one of
// "unplug" "plug" "critical" "low". The caller owns the toast wording and the sound.
function step(prev, pct, charging, hasBattery, notify) {
    var s = { primed: prev.primed, lowArmed: prev.lowArmed, criticalArmed: prev.criticalArmed,
              lastCharging: prev.lastCharging };
    var ev = [];
    if (!hasBattery || !isFinite(pct) || pct <= 0)
        return { state: s, events: ev };

    var wasCharging = s.lastCharging, first = !s.primed;
    s.lastCharging = charging;
    s.primed = true;

    // Re-arm: climbed back above the level by the margin, or the charger is in.
    if (charging || pct >= LOW + REARM) s.lowArmed = true;
    if (charging || pct >= CRITICAL + REARM) s.criticalArmed = true;

    if (first || !notify)
        return { state: s, events: ev };

    if (wasCharging && !charging) ev.push({ kind: "unplug", pct: pct });
    if (!wasCharging && charging) ev.push({ kind: "plug", pct: pct });
    if (charging)
        return { state: s, events: ev };

    if (pct <= CRITICAL && s.criticalArmed) {
        s.criticalArmed = false;
        s.lowArmed = false;                 // the louder one supersedes the other
        ev.push({ kind: "critical", pct: pct });
    } else if (pct <= LOW && s.lowArmed) {
        s.lowArmed = false;
        ev.push({ kind: "low", pct: pct });
    }
    return { state: s, events: ev };
}
