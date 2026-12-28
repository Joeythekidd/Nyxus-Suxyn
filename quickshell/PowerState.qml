pragma Singleton
// Nyxus Suxyn — PowerState: may this ambient thing move right now? ONE gate for the whole shell (T-0116, audit W2-02).
//
// Before this file each surface had its own rule: the sky knew the battery but not an empty chair, the widgets knew the
// lock but not a window on top of them. The answers live here; a surface asks and does not work it out again.
//
//   level     "full"   somebody is there, on mains, no power saver
//             "calm"   on battery, or the power-saver profile is chosen (plugged in or not)
//             "rest"   the session is locked, or nobody is there and nothing is playing, or every screen is off
//   idle      AwayWatch.away: five minutes with no input AND no media playing. A film or a song keeps the desk awake.
//   allScreensOff   every screen is powered off (T-0297): nothing drawn can be seen, whatever plays. Off at once when any
//             screen wakes, and never true on a guess (Sys.qml works it out). For what is only drawn: music, alarms,
//             timers and notices do not ask it.
//   maxHz     the most steps a second any small ambient thing (sky, drift, clock hand) may take now
//   ambientActive   decoration may move at all: "full", and Reduce motion is off
//
// Frames a second by kind (audit §4.9). Reduce motion is not a level: it stills everything but the clock at any level.
//             full   calm   rest
//   sky        15      0      0
//   decor       2      0      0
//   widget      1      1      0
//   fog        72     30      0     (for the bar's fog, which does not read this yet)
//
// COVERED is a question about one place, so it is a function: `screenCovered(screen)` for a whole desktop,
// `rectCovered(...)` for a piece of it. The windows are WinCtl's list, which follows compositor events: no poll, no
// process, no timer here. With no Hyprland the list is empty and nothing is ever "covered".
//
// Every input is an event (UPower, power-profiles-daemon, ext-idle-notify, MPRIS) or Sys's answer. Nothing in this file ticks.
import Quickshell
import QtQuick

Singleton {
    id: power

    // Set by Widgets.qml, which shell.qml hands the session lock. Stays false where there is no session to lock (the
    // greeter loads this file too).
    property bool locked: false

    readonly property bool onBattery: Sys.hasBattery && !Sys.batteryCharging
    readonly property bool powerSaver: Sys.isPowerSaver
    readonly property bool saving: Sys.ambientSaving          // onBattery || powerSaver: the shell's one rule (Sys.qml)
    readonly property bool mediaPlaying: AwayWatch.audible
    readonly property bool idle: AwayWatch.away
    readonly property bool allScreensOff: Sys.allScreensOff === true

    readonly property string level: (power.locked || power.idle || power.allScreensOff) ? "rest" : power.saving ? "calm" : "full"
    readonly property bool ambientActive: power.level === "full" && !Prefs.reducedMotion
    readonly property int maxHz: power.level === "rest" ? 0 : power.ambientActive ? power.skyHz : 1

    readonly property int skyHz: 15
    readonly property var _hz: ({
        "sky":    ({ "full": power.skyHz, "calm": 0,  "rest": 0 }),
        "decor":  ({ "full": 2,           "calm": 0,  "rest": 0 }),
        "widget": ({ "full": 1,           "calm": 1,  "rest": 0 }),
        "fog":    ({ "full": 72,          "calm": 30, "rest": 0 })
    })
    function maxHzFor(kind) {
        const row = power._hz[kind];
        if (row === undefined) return power.maxHz;
        return (Prefs.reducedMotion && kind !== "widget") ? 0 : row[power.level];
    }
    // `screen` (a window's own `screen`) is optional: with it, a kind also rests while windows cover that screen.
    function mayAnimate(kind, screen) {
        return power.maxHzFor(kind) > 0 && !(screen && power.screenCovered(screen));
    }

    // ── covered ──────────────────────────────────────────────────────────
    // Tiled windows leave gaps (20 px at the edge, 20 between), so "the windows cover the desktop" is asked with each
    // window grown by this much. Stars that show only in the gaps hold still; they do not go out.
    readonly property int gapSlack: 24

    function _mon(screen) {
        const all = WinCtl.mons;
        for (let i = 0; screen && i < all.length; i++)
            if (all[i].name === screen.name) return all[i];
        return null;
    }
    // On this monitor and in view now: its open desktop, a pinned window, or the special desktop pulled over it.
    function _inView(w, m) {
        if (w.mon !== m.id || !w.vis || w.mini) return false;
        return w.pinned || (w.special ? (m.special !== "" && w.wsName === m.special) : w.wsId === m.wsId);
    }
    // The work area: the bar's own strip is never under a tiled window and does not count.
    function screenCovered(screen) {
        const m = power._mon(screen);
        return m !== null && power.rectCovered(screen, m.wx - m.x, m.wy - m.y, m.ww, m.wh, power.gapSlack);
    }
    // Do the windows in view on `screen` hide this rectangle between them? Logical px from that screen's own corner.
    function rectCovered(screen, sx, sy, w, h, slack) {
        const m = power._mon(screen);
        if (m === null || w <= 0 || h <= 0) return false;
        const x = m.x + sx, y = m.y + sy, r = x + w, b = y + h;       // WinCtl keeps the whole layout's px
        const grow = slack || 0, boxes = [], xs = [x, r];
        for (let i = 0; i < WinCtl.wins.length; i++) {
            const o = WinCtl.wins[i];
            if (!power._inView(o, m)) continue;
            if ((o.fs & 2) !== 0) return true;                       // true fullscreen: over everything here
            const box = { l: Math.max(x, o.x - grow), t: Math.max(y, o.y - WinCtl.topInset(o.address) - grow),
                          r: Math.min(r, o.x + o.w + grow), b: Math.min(b, o.y + o.h + grow) };
            if (box.l >= box.r || box.t >= box.b) continue;
            boxes.push(box); xs.push(box.l, box.r);
        }
        if (boxes.length === 0) return false;
        // Cut into columns at every window edge; each column must be filled from top to bottom.
        xs.sort((p, q) => p - q);
        boxes.sort((p, q) => p.t - q.t);
        for (let c = 0; c + 1 < xs.length; c++) {
            if (xs[c] === xs[c + 1]) continue;
            let reach = y;
            for (let k = 0; k < boxes.length; k++)
                if (boxes[k].l <= xs[c] && boxes[k].r >= xs[c + 1] && boxes[k].t <= reach) reach = Math.max(reach, boxes[k].b);
            if (reach < b) return false;
        }
        return true;
    }
}
