.pragma library
// HealthGate.js — when "Memory is tight" / "Disk is filling" may pop up as a toast (pure: no QML, no I/O).
//
// Owner request 12-05: these two kept popping up while agents worked. They already live, quietly, on the bar's
// HEALTH line (Condition.qml); a toast is now the rare exception:
//   · memory   only when really low: under 1 GiB available, or swap more than 80 % used. 90 % "used" with
//              a full page cache is a healthy machine and says nothing. At most once per 4 hours.
//   · disk     90 % or more, at most once per 4 hours, EXCEPT it speaks again early when the figure has
//              risen 2+ points since the last toast, or crosses 97 %.
// Thermal and network-down keep their own rules in Sys.qml; this file only gates RAM and disk.

var COOLDOWN_MS = 4 * 60 * 60 * 1000;
var MEM_LOW_GIB = 1.0;
var MEM_CRIT_GIB = 0.5;
var SWAP_LOW = 80;
var SWAP_CRIT = 95;
var DISK_WARN = 90;
var DISK_CRIT = 98;
var DISK_RISE = 2;
var DISK_BIG = 97;

function newState() { return { ramAt: 0, diskAt: 0, diskPct: 0 }; }

// r: { memAvailGiB (<0 = unknown), swapPercent (0 when no swap), diskPercent }
// Returns { events: [{ key, sum, body, crit }], state }. The input state is never mutated.
function decide(state, r, now) {
    var st = { ramAt: state.ramAt || 0, diskAt: state.diskAt || 0, diskPct: state.diskPct || 0 };
    var events = [];

    var avail = (typeof r.memAvailGiB === "number") ? r.memAvailGiB : -1;
    var swap = r.swapPercent || 0;
    var lowMem = (avail >= 0 && avail < MEM_LOW_GIB) || swap > SWAP_LOW;
    if (lowMem && (st.ramAt === 0 || now - st.ramAt >= COOLDOWN_MS || now < st.ramAt)) {  // now < ramAt: clock went back (HF1)
        st.ramAt = now;
        var why = (avail >= 0 && avail < MEM_LOW_GIB)
            ? avail.toFixed(1) + " GiB free" + (swap > SWAP_LOW ? ", swap " + Math.round(swap) + "% full" : "")
            : "swap " + Math.round(swap) + "% full";
        events.push({ key: "ram", crit: (avail >= 0 && avail < MEM_CRIT_GIB) || swap >= SWAP_CRIT,
                      sum: "Memory is tight",
                      body: why + " — if you wait, the kernel may kill apps (including the shell)" });
    }

    var d = r.diskPercent || 0;
    if (d >= DISK_WARN) {
        var first = st.diskAt === 0;
        var due = !first && (now - st.diskAt >= COOLDOWN_MS || now < st.diskAt);  // clock went back (HF1)
        var rose = !first && d - st.diskPct >= DISK_RISE;
        var big = !first && d >= DISK_BIG && st.diskPct < DISK_BIG;
        if (first || due || rose || big) {
            st.diskAt = now; st.diskPct = d;
            events.push({ key: "disk", crit: d >= DISK_CRIT, sum: "Disk is filling",
                          body: d + "% used — if you wait, updates and snapshots start failing" });
        }
    }
    return { events: events, state: st };
}

// Home Base "FLEET URGENT — <machine> ..." toasts (sent by the homebase-push helper through the desktop
// notification service). One about the machine you are sitting at is no toast: the bar's HEALTH line
// already says it. One that names another machine (or no machine) stays. The record is still kept.
// m-24: no machine names ship in the code. The list is the comma-separated settings key
// `fleet_names` (default empty = a stand-alone computer with no fleet), pushed in by the caller.
var FLEET_NAMES = [];  // HF2: every fleet machine
function setFleetNames(csv) {
    FLEET_NAMES = String(csv || "").toLowerCase().split(",").map(function (n) { return n.trim(); })
                                   .filter(function (n) { return n !== ""; });
}
function isOwnFleetUrgent(appName, summary, body, host) {
    if (String(appName || "").toLowerCase().replace(/\s+/g, "") !== "homebase") return false;
    var text = (String(summary || "") + " " + String(body || "")).toLowerCase();
    if (!/fleet\s+urgent/.test(text)) return false;
    var h = String(host || "").trim().toLowerCase();
    if (h === "") return false;
    var tail = h.indexOf("-") >= 0 ? h.substring(h.lastIndexOf("-") + 1) : h;
    function names(n) { return n !== "" && new RegExp("(^|[^a-z0-9])" + n.replace(/[^a-z0-9]/g, "") + "($|[^a-z0-9])").test(text); }
    var own = names(h) || names(tail);
    if (!own) return false;
    for (var i = 0; i < FLEET_NAMES.length; i++)
        if (FLEET_NAMES[i] !== tail && h.indexOf(FLEET_NAMES[i]) < 0 && names(FLEET_NAMES[i])) return false;
    return true;
}
