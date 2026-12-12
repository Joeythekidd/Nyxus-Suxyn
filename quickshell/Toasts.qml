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
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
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
            stack.push({
                remId: rid,
                summary: summary,
                body: body,
                appName: appName,
                // An alarm/timer waits for a tap like a critical one.
                urgency: (rid.length && !own) || (own && own.sticky) ? "critical" : "normal",
                // the arrival wall-clock, captured with the signal
                at: Date.now()
            });
        }
        function onUrgent(summary, body, appName) {
            stack.markNewestCritical();
        }
    }

    // a task card with a progress bar (Store): drawn from Bus.toastProgress, never a server notification
    Connections {
        target: Bus
        function onProgressToast(id, summary, body, value, cancel) { stack.progress(id, summary, body, value, cancel); }
        function onWithdrawToast(summary) { stack.closeBySummary(summary); }
    }

    // ── scripting doors (redesign build phase): read what is showing and close it, so the surface
    // can be checked on the live shell without a pointer. They do nothing a click or Esc could not.
    IpcHandler {
        target: "toasts"
        function state(): string {
            var cards = [];
            for (var i = 0; i < stack.count; i++) {
                var c = stack.cardAt(i);
                if (!c || stack.goneAt(i)) continue;
                var p = c.mapToItem(null, 0, 0);
                cards.push({ x: Math.round(p.x), y: Math.round(p.y), w: Math.round(c.width), h: Math.round(c.height) });
            }
            return JSON.stringify({ count: stack.count, overflow: stack.overflow, visible: root.visible,
                                    win: [Math.round(root.width), Math.round(root.height)], cards: cards });
        }
        function dismissNewest(): string { stack.dismissNewest(); return "dismissed"; }
        // a toast out of nothing, to look at the card (and, with reply = 1, its Reply field)
        function demo(summary: string, body: string, reply: int): string {
            Sys.notified(summary, body, "Demo");
            if (reply > 0) Qt.callLater(function () { var c = stack.cardAt(stack.count - 1); if (c) { c.replyable = true; c.replyHint = "Reply to Demo"; } });
            return "pushed";
        }
        function dismissAll(): string { stack.closeAllCards(); return "closed"; }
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
}
