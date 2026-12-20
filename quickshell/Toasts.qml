// Nyxus Suxyn — the interrupt. Ephemeral toast; the flyout is the inbox.
//
// ══ TRK-3664 · the redesign the owner asked for, 2026-09-01 ════════════════
// *"the notifications were supposed to be like a Hyprland's but better —
// smoother, cleaner, better eye candy — but matching our system."*
//
// Nothing here is copied from dunst, mako or swaync. What those get right is
// the SHAPE of the information (who → what → what you can do about it); what
// they get wrong on this build is that they are a second material. So this is
// the same five things a good notification has to do, built out of the parts
// this shell already owns — `SetSlab`, `GlassEdge`, `Theme`'s one motion
// system — and measured against what was on screen before.
//
//   1 · IT ARRIVES AND LEAVES WITHOUT JARRING. Before: the card faded in over
//       a 14 px lift, and when it went, the ListModel row was deleted under a
//       ColumnLayout — every card above it SNAPPED to its new position in one
//       frame. That snap was the whole "not smooth". Now a card owns a
//       `hFactor` 0→1 that its own height is multiplied by, so it GROWS into
//       the stack and COLLAPSES out of it on `curveRise` / `curveSink`, and
//       the cards around it are carried by the layout at animation rate
//       instead of teleporting. The row is removed only after the collapse.
//   2 · IT READS AT A GLANCE. Sender first — an app icon plate (the real
//       `appIcon`/`image` off the server notification, a monogram when the app
//       ships none) — then the summary, then the body. Three ranks, one
//       column, nothing centred.
//   3 · IT STACKS SANELY. Capped at `toast_stack` cards (default 3). Past the
//       cap the OLDEST is closed, not the newest dropped, and the count of
//       what went is carried on one quiet pill at the far end of the stack.
//       A wall of nine cards cannot happen.
//   4 · URGENCY IS LEGIBLE WITHOUT SHOUTING, IN FORM AS WELL AS COLOUR. The
//       kind rail is a short 2 px TICK beside the title for a routine
//       notification and a full-height 3 px BAR for a critical one. The
//       silhouette differs before the colour is read, which is the build's
//       own rule and also the only version of this that survives being
//       glanced at in peripheral vision.
//   5 · IT IS DISMISSABLE AND ITS ACTIONS ARE OBVIOUS. Hover pauses the whole
//       stack's dwell (you are reading it — it must not evaporate mid-word),
//       raises a close glyph, and shows the notification's own actions as
//       chips. Tapping an action invokes it on the server object.
//
// The dwell itself is now VISIBLE: a hairline along the card's bottom edge
// draining over `toast_seconds`. dunst and mako have no such thing; it is the
// difference between a card that vanishes and a card that finishes.
//
// ══ what did NOT change, and must not ══════════════════════════════════════
// Owner 2026-08-19: KEEP BOTH. The popup is brief. The right-rail badge +
// Notifications flyout is the inbox. Do not put a scrolling list in the thin
// bar (Bar.qml is BQ). If they miss a toast, it is still in the flyout —
// this surface removes only its own `toastModel` card. It MUST NOT call
// `dismiss()` / `expire()` on the server notification. Sys marks every
// arrival `tracked = true`, so the record outlives this fade. (Invoking an
// ACTION is the one thing that touches the server object, and it is not a
// dismissal: it is the user deliberately answering the notification.)
//
// Owner 2026-08-12 overruled HORIZON §5.3's critical-only popup: every
// notification toasts unless DND is on (DND hides this surface, not the
// record). Critical cards wait for a tap; the rest honour `toast_seconds`.
//
// ══ THE MATERIAL, and the rim that was being drawn twice ═══════════════════
// Owner 2026-08-20: the card is an ICE OBJECT, not a glass Pane — an opaque
// elevated body, a glacier seam, no translucent veil (WIP-783). That still
// holds and `SetSlab` (TRK-3370) is what supplies it: opaque `Theme.elevated`
// floor, Start's paint, the widgets' swell, its own GlassEdge and MirrorEdge,
// and a `glacier[4]` seam.
//
// MEASURED DEFECT, fixed here (TRK-3665). The card was carrying FOUR rims:
// SetSlab's GlassEdge (`edging` 0.46) and MirrorEdge (depth 12), then a
// Canvas stroking a 1.2 px `glacier[4]` outline, then a SECOND GlassEdge
// (0.35) and a SECOND MirrorEdge (depth 14, strength 1.0) declared in this
// file. Three of those four are the same edge drawn again at a different
// weight, which is why a 380 px transient card read louder than a page-scale
// pane — the brief for every tuned surface in this build is the opposite
// (SidePanel 0.85, widget chips 0.70/0.85, SetSlab 0.46–0.66, a toast BELOW
// all of them). One rim now: SetSlab's, with `seam: true` so the glacier
// hairline is the slab's rather than a hand-stroked copy, and `lifted` bound
// to hover so the one rim brightens instead of a second one appearing.
//
// The Canvas is gone with it. It existed to stroke that outline and had to be
// `requestPaint()`ed from six change handlers; a rounded rectangle with a
// border does the same thing declaratively and animates for free.
//
// This file still declares a `GlassEdge` with an explicit `body: 0`, because
// it is a layer-shell surface and gate 13pu requires both — but at
// `edging: 0.22` at rest it is the Lip/Sheen only, quieter than anything else
// that floats, which is what a small transient object should be.
//
// ══ COLOUR (owner ruling, 2026-09-01) ══════════════════════════════════════
// Glacier on matte black. No magenta, no rose — `Theme.dangerMi` (#ff2d55) is
// therefore NOT used here even for critical. Ice `glacier[0]` is the routine
// mark, `magma[5]` (#ff7847, hue 19° — ember, not magenta) stays the critical
// mark exactly as the 08-20 ruling set it, and it is 3 px wide on a 380 px
// card. Every other coloured pixel on this surface is glacier or text.
//
// NOTE for anyone widening this: there is no raw hex in this file. Gate 13pu
// fails the build on one.
//
// ══ REDESIGN BUILD PHASE, 2026-11-28 — the port ════════════════════════════
// The card is now the approved mockup (`.preview-home/shell/StToastProbe.qml`,
// render `shots/StToastProbe-magma.png`) and lives in its own file:
//   ToastCard.qml   one card: canonical floating glass (StartSlab, floorOn),
//                   r3, the urgency bar on the LEFT EDGE, title, one body
//                   line, optional sender plate, action buttons in the
//                   approved pill-button family, the hover close as a drawn
//                   NyxIcon; click / middle-click / swipe / right-click.
//   ToastStack.qml  the stack: keys, grow/collapse, cap + "+N more", hover
//                   pause, Esc dismisses the newest, the right-click menu.
//   Toasts.qml      THIS FILE: the layer-shell window, the Settings keys, the
//                   Sys connections and the server-object lookups.
// The notes above describe behaviour that is unchanged unless they name the
// old card's look (sender monogram, URGENT word, app-name / time line, the
// 2 px tick INSIDE the content row): the approved card draws none of those.
// The record contract is unchanged: this surface closes CARDS, never calls
// dismiss()/expire() on a server notification.
//
// ══ T-0043 · THE HERO CARD AND THE URGENT ONE (owner-approved 2026-12-18) ════
// Three places now, by what a notification asks of you:
//   nothing (no buttons, not urgent)   the bar's middle slot, no card            (T-0030, unchanged)
//   an ANSWER (buttons, a typed reply,  a HERO CARD: top-centre, a little wider    (`hero`, `heroStack`)
//     an alarm's Snooze / Dismiss)       (heroW), the same card on the same glass
//   anything else that is a card        the corner pile, as before               (`stack`)
// Which of the last two it is can only be read off the server object, and that is findable one turn
// after the arrival (see `_lookup`), so every arrival that is not a reminder now waits that one turn.
// The 09-19 ruling (bottom only) is about the corner the pile sits in; it still offers no top corner.
// An URGENT notification is still a critical card that waits for a tap. While it waits, Prefs.stageAlarm
// names it and the bar's middle slot holds it in the danger colour (Bar.qml, "THE CRITICAL STATE").
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications
import QtQuick

PanelWindow {
    id: root
    WlrLayershell.layer: WlrLayer.Overlay
    // See Bar.qml: the blur floor only matches ^(nyxus.*)$.
    WlrLayershell.namespace: "nyxus-toasts"
    // Esc dismisses the newest card (INTERACTION_GAPS §16). A key only reaches a
    // layer surface that holds keyboard focus, so the window asks for it ON
    // DEMAND, and only while the pointer is over the stack: typing can never be
    // taken by a toast you are not pointing at. At every other moment it is
    // `None`, exactly as before.
    WlrLayershell.keyboardFocus: stack.hovered ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    // ── what Settings ▸ Notifications owns ──────────────────────────────
    // Defaults match that page. Bar.qml is not consulted.
    readonly property string corner: {
        var v = SettingsStore.stringValue("toast_corner", "bottom-right");
        // Owner 2026-09-19: bottom only. Old top-* values fall to the same side.
        if (v === "bottom-left" || v === "top-left")
            return "bottom-left";
        return "bottom-right";
    }
    readonly property bool atLeft: root.corner.indexOf("left") >= 0
    readonly property bool atTop: false

    readonly property int stayMs: Math.max(2000,
        Math.round(SettingsStore.numberValue("toast_seconds", 6) * 1000))

    // How many cards may share the screen. Clamped here as well as on the
    // page: a hand-edited settings.json cannot ask for a wall.
    readonly property int maxCards: Math.max(1, Math.min(5,
        Math.round(SettingsStore.numberValue("toast_stack", 3))))

    readonly property bool wantActions: SettingsStore.boolValue("toast_actions", true)

    // Reduced motion (Settings ▸ Accessibility, `reduced_motion`): every move
    // is instant and the draining dwell hairline is not drawn. The dwell TIMING
    // is untouched.
    readonly property bool still: Prefs.reducedMotion

    readonly property bool wantDwellBar:
        SettingsStore.boolValue("toast_dwell", true) && !root.still

    // Owner 2026-08-19: optical air above the bar. The window clears the bar
    // (bottom margin chromeH + s5) and the card sits bloomPad further up.
    // 2026-11-28: the window now runs to the screen edge on its anchored side
    // and the stack keeps the same s5 inset INSIDE it, so a card swiped toward
    // the edge slides off the screen instead of being cut 12 px short of it.
    // The card lands on exactly the pixels it did before.
    anchors {
        left: root.atLeft
        right: !root.atLeft
        top: root.atTop
        bottom: !root.atTop
    }
    margins {
        bottom: root.atTop ? 0 : (Theme.chromeH + Theme.s5)
        top: root.atTop ? Theme.s5 : 0
        right: 0
        left: 0
    }

    readonly property int cardW: 380
    // T-0043: a card that asks for an answer is this wide, top-centre (the corner card stays 380)
    readonly property int heroW: 460
    // the two piles and the hero cards' window, by name (the doors and the tests read them)
    readonly property alias cornerPile: stack
    readonly property alias heroPile: heroStack
    readonly property alias heroWindow: hero

    implicitWidth: stack.count > 0 ? (root.cardW + Theme.bloomPad + Theme.s5) : 1

    // Envelope sized to the cards that are actually up (no fixed overlay).
    implicitHeight: stack.count > 0
                    ? (Theme.bloomPad * 2 + stack.count * 168 + 40)
                    : 1

    mask: Region { item: stack.count > 0 ? stack : null }
    visible: stack.count > 0

    // ══ finding the server object for an arrival ═════════════════════════
    // `Sys.notified` carries only (summary, body, appName). Sys marks every
    // arrival `tracked = true` BEFORE it emits, so the object reaches
    // `Sys.notifications` for the same arrival — but NOT yet inside the signal
    // (measured 2026-09-01), so the stack calls `resolve()` one turn of the
    // event loop after the card exists. A card whose sender is gone by then
    // simply has no plate and no buttons.
    function _lookup(summary, appName) {
        var model = Sys.notifications;
        if (!model)
            return null;
        var list = (model.values !== undefined && model.values !== null)
                   ? model.values : model;
        if (!list)
            return null;
        var best = null;
        for (var i = 0; i < list.length; i++) {
            var n = list[i];
            if (!n)
                continue;
            var s = String(n.summary || n.appName || "Notification");
            if (s !== String(summary))
                continue;
            if (String(n.appName || "") !== String(appName))
                continue;
            if (best === null || n.id > best.id)
                best = n;
        }
        return best;
    }

    // The sender's own icon, if it sent one. `image` is the raw pixmap a
    // messaging app attaches; `appIcon` is an icon-theme name. Everything is
    // guarded: a notification object can be torn down by its app at any
    // moment and a throw here would take the whole surface with it.
    function iconFor(n) {
        if (!n)
            return "";
        try {
            var img = String(n.image || "");
            if (img !== "")
                return img;
        } catch (e1) {
            return "";
        }
        var name = "";
        try {
            name = String(n.appIcon || "");
        } catch (e2) {
            return "";
        }
        if (name === "")
            return "";
        if (name.charAt(0) === "/" || name.indexOf("file:") === 0)
            return name;
        try {
            return LookIcons.path(name);
        } catch (e3) {
            return "";
        }
    }

    // The freedesktop "default" action — what the SENDER wants to happen when
    // the notification itself is clicked (open the mail, the chat, the crash
    // report). Null when the sender did not offer one. 2026-11-13: a tap on
    // the card used to dismiss it and nothing else.
    function defaultFor(n) {
        if (!n)
            return null;
        var list = null;
        try {
            list = n.actions;
        } catch (e1) {
            return null;
        }
        if (!list)
            return null;
        for (var i = 0; i < list.length; i++) {
            try {
                if (String(list[i].identifier || "") === "default")
                    return list[i];
            } catch (e2) {
            }
        }
        return null;
    }

    // Alarm and timer cards carry three buttons wired to the Reminders store
    // (APPS step 4). They are shaped like a NotificationAction ({text,
    // invoke}) so the button row draws them; they are not subject to the
    // toast_actions switch because an alarm you cannot snooze is the problem
    // they solve.
    function snoozeActs(id) {
        return [
            { text: qsTr("Snooze 5"),  invoke: function () { Reminders.snooze(id, 5); } },
            { text: qsTr("Snooze 10"), invoke: function () { Reminders.snooze(id, 10); } },
            { text: qsTr("Dismiss"),   invoke: function () { Reminders.dismiss(id); } }
        ];
    }

    // At most three, and never the freedesktop "default" action — that one is
    // the whole card, not a button, and rendering it gives every notification
    // a button labelled "Default".
    function actionsFor(n) {
        if (!root.wantActions || !n)
            return [];
        var list = null;
        try {
            list = n.actions;
        } catch (e1) {
            return [];
        }
        if (!list)
            return [];
        var out = [];
        for (var i = 0; i < list.length && out.length < 3; i++) {
            var a = list[i];
            var label = "";
            try {
                label = String(a.text || "");
            } catch (e2) {
                continue;
            }
            if (label === "")
                continue;
            var id = "";
            try {
                id = String(a.identifier || "");
            } catch (e3) {
                id = "";
            }
            if (id === "default")
                continue;
            out.push(a);
        }
        return out;
    }

    // What ToastStack asks for, one event-loop turn after a card exists.
    function resolve(summary, appName, remId) {
        var n = root._lookup(summary, appName);
        return {
            iconSrc: root.iconFor(n),
            acts: (remId && remId.indexOf("act:") === 0) ? Bus.toastActsFor(remId)
                  : (remId && remId.length) ? root.snoozeActs(remId) : root.actionsFor(n),
            defaultAct: root.defaultFor(n),
            canReply: root.canReply(n),
            replyHint: root.replyHint(n)
        };
    }
    // inline reply (audit E1): the sender said it takes one
    function canReply(n) {
        try { return !!(n && n.hasInlineReply); } catch (e) { return false; }
    }
    function replyHint(n) {
        try { return n && n.hasInlineReply ? String(n.inlineReplyPlaceholder || "") : ""; } catch (e) { return ""; }
    }
    function sendReply(summary, appName, text) {
        var n = root._lookup(summary, appName);
        try { if (n && n.hasInlineReply) n.sendInlineReply(String(text)); } catch (e) { console.warn("[Toasts] inline reply failed: " + e); }
    }

    // EVERY notification toasts, not only Critical ones (owner, 2026-08-12).
    // Do NOT "fix" this back to `onUrgent`. Do-not-disturb is unaffected:
    // `Sys.onNotification` returns before emitting either signal when DND is on.
    //
    // ⚠ THE COUPLING: urgency arrives on a SECOND signal. This depends on
    // `Sys.qml` emitting `notified` and then `urgent` for the same
    // notification, synchronously, from the one `onNotification` handler. If
    // that order ever changes, the bar goes quiet rather than wrong.
    Connections {
        target: Sys
        function onNotified(summary, body, appName) {
            var pt = Reminders.pendingToast;
            var rid = (pt && pt.summary === summary && pt.body === body) ? String(pt.id) : "";
            // a card with buttons the shell itself supplied (Bus.announceWith): disk space, "what changed" …
            var own = Bus.takeToastActs(summary, body);
            if (own) rid = own.id;
            var card = {
                remId: rid,
                summary: summary,
                body: body,
                appName: appName,
                // An alarm/timer waits for a tap like a critical one.
                urgency: (rid.length && !own) || (own && own.sticky) ? "critical" : "normal",
                // the arrival wall-clock, captured with the signal
                at: Date.now()
            };
            // T-0030: an everyday notification goes on the bar's stage and no card opens. Whether THIS one is
            // everyday cannot be read here (its server object is not findable inside the signal, see `_lookup`),
            // so it waits one turn of the event loop for the answer. What can be settled now is settled now.
            var server = root._fromServer(appName);
            if (rid !== "") {
                // a reminder (Snooze / Dismiss) or a card with the shell's own buttons: never the bar's, and it
                // asks for an answer, so it is a hero card (T-0043). Nothing about it has to be looked up.
                root._staged = null;
                root.place(card);
                return;
            }
            // T-0043: which card it is (hero or corner) hangs on the same answer, so the others all wait the turn.
            // `may` is settled here, inside the signal: was the bar's stage a candidate for this arrival at all?
            root._waiting = root._waiting.concat([{ card: card, server: server, may: root.stageMay(rid, own), crit: false }]);
            decideLater.restart();
        }
        function onUrgent(summary, body, appName) {
            // T-0030: Sys says "urgent" in the same breath as the arrival, i.e. while it is still waiting for
            // its answer. Then the answer is known: it is a card, and a critical one. Which card (hero or
            // corner) is settled with the rest, one turn on (T-0043).
            var w = root._waiting;
            for (var i = w.length - 1; i >= 0; i--) {
                if (w[i].crit || w[i].card.summary !== summary || w[i].card.appName !== appName)
                    continue;
                w[i].card.urgency = "critical";
                w[i].crit = true;
                return;
            }
            // Or the word comes later, about the one already on the bar: it becomes a card after all.
            var s = root._staged;
            if (s && s.summary === summary && s.appName === appName) {
                root._staged = null;
                Prefs.stageNoteGone(summary);
                root.alarm(root.place({ remId: "", summary: summary, body: body, appName: appName,
                                        urgency: "critical", at: Date.now() }), appName, summary, body);
                return;
            }
            // Or later still, about a card that is already up.
            root.alarm(root._markCritical(summary, appName), appName, summary, body);
        }
    }

    // ── which notifications the bar's stage may take (T-0030) ───────────────
    // Only the everyday kind: nothing to press, nothing to answer, not urgent, and a bar in view to show
    // it on. Everything else is a card, as before. Either way it is in the notification panel's history.
    property var _staged: null
    // arrivals waiting one turn for their answer: [{ card, server }]
    property var _waiting: []
    Timer { id: decideLater; interval: 0; repeat: false; onTriggered: root._decide() }
    function _decide() {
        var w = root._waiting;
        root._waiting = [];
        for (var i = 0; i < w.length; i++) {
            var c = w[i].card;
            if (!w[i].crit && w[i].may && root.stagePassive(c.summary, c.appName, w[i].server)) {
                root._staged = { summary: c.summary, body: c.body, appName: c.appName };
                Prefs.stageNote(c.appName, c.summary, c.body);
            } else {
                root._staged = null;
                var at = root.place(c);
                if (w[i].crit)
                    root.alarm(at, c.appName, c.summary, c.body);
            }
        }
    }

    // ── hero or corner (T-0043) ─────────────────────────────────────────────
    // Does this card ask for an answer? A reminder or one of the shell's own cards (`remId`) always does.
    // For an app's notification it is read off the server object, so this is asked one turn after the
    // arrival, never inside the signal. It counts the buttons the card will really draw (`actionsFor`:
    // none when Settings > Notifications has the buttons switched off).
    function answerable(c) {
        if (String(c.remId || "") !== "")
            return true;
        var n = root._lookup(c.summary, c.appName);
        return root.actionsFor(n).length > 0 || root.canReply(n);
    }
    // Opens the card where it belongs. Says where, so the urgent one can be followed.
    function place(c) {
        var st = root.answerable(c) ? heroStack : stack;
        return { stack: st, key: st.push(c) };
    }
    // "urgent" said about a card that is already up: the newest card of either pile, if it is that one.
    function _markCritical(summary, appName) {
        var piles = [heroStack, stack];
        for (var p = 0; p < piles.length; p++) {
            var i = piles[p].count - 1;
            var c = i >= 0 ? piles[p].cardAt(i) : null;
            if (c && !piles[p].goneAt(i) && c.summary === String(summary) && c.appName === String(appName)) {
                piles[p].markNewestCritical();
                return { stack: piles[p], key: piles[p].keyAt(i) };
            }
        }
        stack.markNewestCritical();     // as before T-0043: the newest corner card
        return null;
    }

    // ── the urgent one that is waiting (T-0043) ─────────────────────────────
    // Prefs.stageAlarm names the newest urgent notification whose card is still up; the bar holds its
    // critical state for exactly that long. A card that leaves (answered, closed, the cap) is noticed when
    // its row goes, i.e. once its collapse has played. No timer runs for this.
    property var _alarms: []            // [{ id, stack, key, app, title, body }], oldest first
    property int _alarmSeq: 0
    function alarm(at, app, title, body) {
        if (!at)
            return;
        root._alarmSeq = root._alarmSeq + 1;
        root._alarms = root._alarms.concat([{ id: root._alarmSeq, stack: at.stack, key: at.key, app: String(app || ""),
                                              title: String(title || ""), body: String(body || "") }]);
        root._alarmTell();
    }
    function _alarmTell() {
        var live = [];
        for (var i = 0; i < root._alarms.length; i++) {
            var a = root._alarms[i], r = a.stack.rowFor(a.key);
            if (r >= 0 && !a.stack.goneAt(r))
                live.push(a);
        }
        if (live.length !== root._alarms.length)
            root._alarms = live;
        var top = live.length > 0 ? live[live.length - 1] : null;
        var cur = Prefs.stageAlarm;
        if (top === null) {
            if (cur !== null)
                Prefs.stageAlarm = null;
        } else if (cur === null || cur.id !== top.id) {
            Prefs.stageAlarm = { id: top.id, app: top.app, title: top.title, body: top.body };
        }
    }
    Connections { target: stack;     function onCountChanged() { root._alarmTell(); } }
    Connections { target: heroStack; function onCountChanged() { root._alarmTell(); } }
    Component.onDestruction: Prefs.stageAlarm = null
    // Did this arrival come through the notification server (an app sent it), or is it the shell's own notice
    // (Sys.announce)? Sys writes a history record for a server arrival BEFORE it emits, and none for its own
    // notices, so a new first record for this app is the server's signature. Read inside the signal.
    property real _histTs: -1
    property int _histLen: -1
    function _fromServer(appName) {
        var h = Sys.notifHistory;
        var e = (h && h.length) ? h[0] : null;
        var len = h ? h.length : 0;
        var ts = e ? Number(e.ts) : -1;
        var fresh = (ts !== root._histTs || len !== root._histLen) && e !== null && (Date.now() - ts) < 2000;
        root._histTs = ts;
        root._histLen = len;
        return fresh && String(e.app || "") === String(appName || "");
    }
    // Settled inside the signal: is the bar's stage even a candidate for this arrival?
    function stageMay(rid, own) {
        if (!Prefs.stageLive)
            return false;                       // switched off, or no bar in view (fullscreen): a card
        if (String(rid || "") !== "" || own)
            return false;                       // a reminder (Snooze / Dismiss) or a card with its own buttons
        return true;
    }
    function hasButtons(n) {
        var list = null;
        try { list = n ? n.actions : null; } catch (e1) { return true; }
        if (!list)
            return false;
        for (var i = 0; i < list.length; i++) {
            try {
                if (String(list[i].text || "") !== "" && String(list[i].identifier || "") !== "default")
                    return true;
            } catch (e2) {
                return true;
            }
        }
        return false;
    }
    // Settled one turn later, when the server object can be found: is it the everyday kind?
    function stagePassive(summary, appName, server) {
        if (!Prefs.stageLive)
            return false;                       // the bar went out of view in the meantime: a card
        var n = root._lookup(summary, appName);
        if (!n)
            return !server;                     // the shell's own plain notice has no server object and nothing
                                                // to press: the bar. An app's notification that cannot be read
                                                // (it may have buttons) is never guessed at: a card.
        try {
            if (n.urgency === NotificationUrgency.Critical)
                return false;
        } catch (e) {
            return false;
        }
        return !root.hasButtons(n) && !root.canReply(n);
    }
    Connections {
        target: Prefs
        // Clicking it on the bar does what clicking the card would have done; with nothing to do, the panel opens.
        function onStageNoteTapped(app, title) {
            var act = root.defaultFor(root._lookup(title, app));
            if (act)
                stack.invoke(act);
            else
                Bus.openFlyoutAt("notifications");
        }
    }

    // a task card with a progress bar (Store): drawn from Bus.toastProgress, never a server notification
    Connections {
        target: Bus
        function onProgressToast(id, summary, body, value, cancel) { stack.progress(id, summary, body, value, cancel); }
        function onWithdrawToast(summary) { stack.closeBySummary(summary); heroStack.closeBySummary(summary); }
    }

    // where a pile's live cards are, in its own window (for the `state` door)
    function _cardRects(st) {
        var cards = [];
        for (var i = 0; i < st.count; i++) {
            var c = st.cardAt(i);
            if (!c || st.goneAt(i)) continue;
            var p = c.mapToItem(null, 0, 0);
            cards.push({ x: Math.round(p.x), y: Math.round(p.y), w: Math.round(c.width), h: Math.round(c.height) });
        }
        return cards;
    }

    // ── scripting doors (redesign build phase): read what is showing and close it, so the surface
    // can be checked on the live shell without a pointer. They do nothing a click or Esc could not.
    IpcHandler {
        target: "toasts"
        function state(): string {
            // `count`, `overflow`, `visible`, `win`, `cards`: the corner pile, as always. T-0043 adds the hero pile beside it.
            return JSON.stringify({ count: stack.count, overflow: stack.overflow, visible: root.visible,
                                    win: [Math.round(root.width), Math.round(root.height)], cards: root._cardRects(stack),
                                    hero: { count: heroStack.count, overflow: heroStack.overflow, visible: hero.visible,
                                            win: [Math.round(hero.width), Math.round(hero.height)], cards: root._cardRects(heroStack) },
                                    alarm: Prefs.stageAlarm !== null });
        }
        function dismissNewest(): string { if (!heroStack.dismissNewest()) stack.dismissNewest(); return "dismissed"; }
        // a toast out of nothing, to look at the card (and, with reply = 1, the hero card with its Reply field)
        function demo(summary: string, body: string, reply: int): string {
            if (reply > 0) {
                heroStack.push({ summary: summary, body: body, appName: "Demo", urgency: "normal", at: Date.now() });
                demoReply.restart();
                return "pushed";
            }
            Sys.notified(summary, body, "Demo");
            return "pushed";
        }
        function dismissAll(): string { stack.closeAllCards(); heroStack.closeAllCards(); return "closed"; }
    }
    // after the card's own look-up (one turn), which would otherwise switch the field back off
    Timer {
        id: demoReply
        interval: 40
        onTriggered: { var c = heroStack.cardAt(heroStack.count - 1); if (c) { c.replyable = true; c.replyHint = "Reply to Demo"; } }
    }

    ToastStack {
        id: stack
        // login-handoff-1212: a toast that arrives while the login picture is still up ("Wi-Fi connected") was drawn OVER
        // it (fence frames int12-curtain c13..c19). It waits unseen and comes up with the desktop instead.
        opacity: Bus.loginHold ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.durCeremony; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
        anchors {
            left: root.atLeft ? parent.left : undefined
            right: !root.atLeft ? parent.right : undefined
            top: root.atTop ? parent.top : undefined
            bottom: !root.atTop ? parent.bottom : undefined
        }
        anchors.leftMargin: root.atLeft ? Theme.s5 : 0
        anchors.rightMargin: root.atLeft ? 0 : Theme.s5
        anchors.bottomMargin: root.atTop ? 0 : Theme.bloomPad
        anchors.topMargin: root.atTop ? Theme.bloomPad : 0
        focus: true

        host: root
        screen: root.screen
        atLeft: root.atLeft
        atTop: root.atTop
        cardW: root.cardW
        stayMs: root.stayMs
        maxCards: root.maxCards
        wantDwellBar: root.wantDwellBar
        still: root.still
    }

    // ══ T-0043 · THE HERO CARDS' WINDOW ════════════════════════════════════
    // Its own layer surface: one surface cannot be in the corner and at the top. Anchored to the top edge
    // alone, so the compositor centres it; nothing here measures the screen. Same namespace (the blur floor
    // matches ^(nyxus.*)$), same envelope rule, same keyboard rule as the corner window above. The window
    // touches the top edge and the pile keeps its air INSIDE it (s5 + bloomPad), so the cards start clear of
    // the pull-down's 8 px strip there; the input mask is the pile alone, so that air takes no clicks.
    PanelWindow {
        id: hero
        screen: root.screen
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "nyxus-toasts"
        WlrLayershell.keyboardFocus: heroStack.hovered ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        anchors { top: true }
        implicitWidth: heroStack.count > 0 ? (root.heroW + Theme.bloomPad * 2) : 1
        implicitHeight: heroStack.count > 0 ? (hero.pileH + Math.ceil(hero.dropRoom)) : 1
        mask: Region { item: heroStack.count > 0 ? heroStack : null }
        visible: heroStack.count > 0

        // ── T-0045 (PRP-0077) · BELOW AN OPEN PULL-DOWN SHEET ──────────────────
        // The quick sheet (PullGlance) hangs from the same top centre and is wider than a hero card, so a
        // card that arrived while it was open lay on top of it. The sheet is never closed for a card (a
        // note being typed in it must not be lost to a battery warning); the pile starts below it instead:
        // `dropWant` is the open sheet's reach (Bus.pullDownSheetH, 0 while it is shut or on another
        // screen). The pile eases there INSIDE this window (heroStack.drop, below); the window itself only
        // changes height twice: it takes the room at once when the sheet opens and gives it back when the
        // pile has come back up, so no card is cut on the way and nothing is resized every frame. The
        // input mask is still the pile alone, so the sheet under the empty part keeps its clicks.
        property var _scr: root.screen      // held as a var: the screen object has no static type to read from
        function _sheetHere() {
            var mine = hero._scr ? String(hero._scr.name || "") : "";
            return Bus.pullDownScreen === "" || mine === "" || Bus.pullDownScreen === mine;
        }
        // On a short screen (768 px, two cards) the whole reach would push the last card off the bottom. A
        // card that cannot be reached is worse than one that overlaps the sheet, so the step is cut to what
        // keeps the pile on the screen.
        function _fit(reach, screenH, pileH) {
            if (!(screenH > 0))
                return reach;
            return Math.max(0, Math.min(reach, screenH - pileH));
        }
        readonly property real pileH: Theme.s5 + Theme.bloomPad * 2 + heroStack.count * 168 + 40
        readonly property real dropWant: (Bus.pullDownOpen && Bus.pullDownSheetH > 0 && hero._sheetHere())
                                         ? hero._fit(Bus.pullDownSheetH, hero._scr ? Number(hero._scr.height || 0) : 0, hero.pileH) : 0
        property real dropRoom: 0
        onDropWantChanged: {
            if (hero.dropWant >= hero.dropRoom) { dropSettle.stop(); hero.dropRoom = hero.dropWant; }
            else dropSettle.restart();
        }
        Timer { id: dropSettle; interval: Theme.durBase + 60; onTriggered: hero.dropRoom = hero.dropWant }
        Component.onCompleted: hero.dropRoom = hero.dropWant

        ToastStack {
            id: heroStack
            opacity: Bus.loginHold ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.durCeremony; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
            anchors.top: parent.top
            anchors.topMargin: Theme.s5 + Theme.bloomPad + heroStack.drop
            anchors.horizontalCenter: parent.horizontalCenter
            focus: true
            // T-0045: how far the pile stands below its usual place (the open pull-down sheet's reach)
            property real drop: hero.dropWant
            Behavior on drop { NumberAnimation { duration: root.still ? 0 : Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }

            host: root
            screen: root.screen
            atLeft: false
            atTop: true
            cardW: root.heroW
            stayMs: root.stayMs
            maxCards: root.maxCards
            wantDwellBar: root.wantDwellBar
            still: root.still
        }
    }
}
