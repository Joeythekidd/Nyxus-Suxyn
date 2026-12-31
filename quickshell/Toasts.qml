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
    // `None`, exactly as before. T-0218: a reply that is being written keeps it, wherever the pointer goes: the words
    // went to the window underneath as soon as the mouse left the card.
    WlrLayershell.keyboardFocus: stack.hovered || stack.replies > 0 ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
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
                    ? (Theme.bloomPad * 2 + stack.count * 168 + 40 + Math.ceil(root.liftRoom))
                    : 1

    // ── T-0249 (PRP-0472) · CLEAR OF THE ROOMS MAP ──────────────────────────
    // The Rooms map (Station) comes up in a bottom corner, by default the one the cards use, and lay on top of them. The pile
    // stands above it instead, the way the hero cards stand below an open pull-down sheet (T-0045, below): `liftWant` is how far,
    // 0 while the map is down, in the other corner or on another screen. The pile eases up and down INSIDE this window
    // (stack.lift); the window takes the room at once and gives it back when the pile is down again, so no card is cut on the way.
    // The map goes by itself about a second after the last step, maybe with the mouse on a card's button: the pile then waits
    // until the mouse has left the card (`stack.held`).
    readonly property real below: Theme.chromeH + Theme.s5 + Theme.bloomPad      // from the screen's edge to the pile at rest
    property var _deskOf: root.screen       // held as a var, as hero._scr is
    readonly property bool _mapHere: Bus.roomsMapReach > 0 && Bus.roomsMapLeft === root.atLeft && !root.atTop
                                     && (!root._deskOf || Bus.roomsMapScreen === String(root._deskOf.name || ""))
    // On a short screen the step is cut to what keeps the pile on the screen, as for the hero cards.
    readonly property real liftWant: root._mapHere
        ? Math.max(0, Math.min(Bus.roomsMapReach + Theme.s5 - root.below,
                               root._deskOf && root._deskOf.height > 0 ? root._deskOf.height - root.below - stack.implicitHeight - Theme.s5 : Infinity))
        : 0
    property real liftTo: 0
    property real liftRoom: 0
    function _lift() {
        if (root.liftWant < root.liftTo && stack.held)
            return;
        root.liftTo = root.liftWant;
        if (root.liftTo >= root.liftRoom) { liftSettle.stop(); root.liftRoom = root.liftTo; }
        else liftSettle.restart();
    }
    onLiftWantChanged: root._lift()
    Connections { target: stack; function onHeldChanged() { root._lift(); } }
    Timer { id: liftSettle; interval: Theme.durBase + 60; onTriggered: root.liftRoom = root.liftTo }

    mask: Region { item: stack.count > 0 ? stack : null }
    visible: stack.count > 0

    // ══ finding the server object for an arrival ═════════════════════════
    // `Sys.notified` carries only (summary, body, appName). Sys marks every
    // arrival `tracked = true` BEFORE it emits, so the object reaches
    // `Sys.notifications` for the same arrival — but NOT yet inside the signal
    // (measured 2026-09-01), so the stack calls `resolve()` one turn of the
    // event loop after the card exists. A card whose sender is gone by then
    // simply has no plate and no buttons.
    //
    // WHICH object: names are not enough. An app may have two up under one name (two downloads, two messages from
    // the same person), and then the newest of that name is the wrong one for the older card. So a card that came
    // from the server carries the server's id (`id` in its record, "srv:<id>" as the card's `remId`), and everything
    // that is asked for it is asked inside `_about(id, ...)`: that object and no other, or none when it is gone.
    // Only what has no id goes by name: the shell's own notices.
    property real _asking: 0
    function _about(id, ask) {
        var was = root._asking;
        root._asking = id > 0 ? id : 0;
        try { return ask(); } finally { root._asking = was; }
    }
    function _serverKey(id) { return id > 0 ? "srv:" + id : ""; }
    // the live card of a server notification: { stack, row, card }, or null when it has none (left, or never had one)
    function _cardOf(id) {
        if (!(id > 0))
            return null;
        var piles = [heroStack, stack];
        for (var p = 0; p < piles.length; p++) {
            for (var i = piles[p].count - 1; i >= 0; i--) {
                var c = piles[p].goneAt(i) ? null : piles[p].cardAt(i);
                if (c && c.parent.remId === root._serverKey(id))
                    return { stack: piles[p], row: i, card: c };
            }
        }
        return null;
    }
    // The bar names what is clicked on it by app and title only: the id of what it is showing under that name.
    property var _noted: null           // the last one handed to the bar: { id, summary, body, appName }
    function _onBar(summary, appName) {
        var a = Prefs.stageAlarm ? root._alarms[root._alarms.length - 1] : null;
        if (a && a.title === String(summary) && a.app === String(appName))
            return a.server;
        var n = root._noted;
        return n && n.summary === summary && n.appName === appName ? n.id : 0;
    }
    function _lookup(summary, appName) {
        var model = Sys.notifications;
        if (!model)
            return null;
        var list = (model.values !== undefined && model.values !== null)
                   ? model.values : model;
        if (!list)
            return null;
        var id = root._asking > 0 ? root._asking : root._onBar(summary, appName);
        var best = null;
        for (var i = 0; i < list.length; i++) {
            var n = list[i];
            if (!n)
                continue;
            if (id > 0) {
                if (n.id === id)
                    return n;
                continue;
            }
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
        if (name !== "" && (name.charAt(0) === "/" || name.indexOf("file:") === 0))
            return name;
        try {
            // T-0171: a name another icon set uses for a THING this theme draws (KDE Connect's phone, an input
            // method's keyboard) is that thing, in colour, as in the tray (LookIcons.thingName)
            var thing = name !== "" ? LookIcons.thingName(name) : "";
            if (thing !== "")
                return LookIcons.thing(thing, false);
            var found = name !== "" ? LookIcons.path(name) : "";
            if (found !== "")
                return found;
            return root.senderIcon(n);
        } catch (e3) {
            return "";
        }
    }
    // T-0171: the sender sent no picture and no icon (or a name no icon theme draws). It is still an app this
    // computer knows: its own icon, by the desktop entry the notice names, else by the name it gives itself. The
    // rule is the tray's (LookIcons.appIconOf): only an entry that IS that word, and never when two entries with
    // different icons answer alike; then the card keeps its bell. An icon that is a picture FILE is marked "#app",
    // so the card draws it as the sender's icon and never as the notice's own picture (ToastCard.pic).
    function senderIcon(n) {
        var entries = null, icon = "";
        try {
            entries = DesktopEntries.applications.values;
            var de = String(n.desktopEntry || "");
            if (de !== "")
                icon = LookIcons.appIconOf(entries, de, "");
            if (icon === "")
                icon = LookIcons.appIconOf(entries, String(n.appName || ""), "");
        } catch (e) {
            return "";
        }
        if (icon === "")
            return "";
        if (icon.charAt(0) === "/")
            return "file://" + icon + "#app";
        if (icon.indexOf("file:") === 0)
            return icon + "#app";
        return LookIcons.path(icon);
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
        if (remId && remId.indexOf("srv:") === 0)
            return root._about(Number(remId.slice(4)), function () { return root.resolve(summary, appName, ""); });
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
    // Wired to the card itself when it is placed: the stack can only say the card's name (`host.sendReply`, which is
    // why this has another one), and a reply must not reach another chat of the same name.
    function _replyTo(id, text) {
        var n = root._about(id, function () { return root._lookup("", ""); });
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
                id: rid === "" ? Sys.arrivingId : 0,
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

    // ── a REPLACED notification (countdown, download, volume) ───────────────
    // It is shown again where it already is: the waiting arrival, the card that is up, the bar's line. "It" is the
    // server's id, never the name: another card of the same name is another notification and is left alone.
    //
    // THE RULE WHEN ITS CARD HAS LEFT. The update always reaches the entry in the inbox (the server object itself). A
    // card opens for it only
    //   · when it turned urgent: always, however the card left;
    //   · when the card left BY ITSELF, its time over, and the summary now says something else ("Downloading" became
    //     "Finished"). A new body is not enough, nor a new percentage, in the summary either: that is every tick.
    // A card the PERSON closed (by hand, or by answering it) and one the CAP took stay away. The cap's is one of the
    // pill's "+N more waiting" as long as it waits, and is counted there once (ToastStack `capped`).
    // The bar's line is not a card: an everyday notice whose card left by itself is told there again.
    property var _away: ({})            // server id -> { why, summary, critical } of a card that left
    function _onLeft(remId, summary, critical, why) {
        if (remId.indexOf("srv:") === 0 && why !== "moved" && why !== "over")
            root._away[remId.slice(4)] = { why: why, summary: summary, critical: critical };
        if (why === "cap")
            root._forgetEnded();        // its notice may have been over while the card was still up
    }
    function _saying(summary) { return String(summary).replace(/%\s?\d+([.,]\d+)?|\d+([.,]\d+)?\s?%/g, "%"); }
    function _staysAway(card, away, critical) {
        if (critical && !away.critical)
            return false;
        if (away.why !== "time")
            return true;
        if (root._saying(card.summary) !== root._saying(away.summary))
            return false;
        return !(root.stageMay("", null) && root._about(card.id, function () { return root.stagePassive(card.summary, card.appName, true); }));
    }
    Connections { target: stack;     function onCardLeft(remId, summary, critical, why) { root._onLeft(remId, summary, critical, why); } }
    Connections { target: heroStack; function onCardLeft(remId, summary, critical, why) { root._onLeft(remId, summary, critical, why); } }
    // Ended by its sender, or put away in the inbox: it waits no longer, any live toast card closes, and its number never comes again.
    Connections { target: Sys.notifications; ignoreUnknownSignals: true; function onValuesChanged() { root._forgetEnded(); } }
    function _forgetEnded() {
        var model = Sys.notifications;
        if (!model)
            return;
        var list = (model.values !== undefined && model.values !== null) ? model.values : model;
        if (!list)
            return;
        var live = {};
        for (var i = 0; i < list.length; i++)
            if (list[i])
                live[String(list[i].id)] = true;
        Object.keys(root._away).forEach(function (id) {
            if (!live[id])
                delete root._away[id];
        });
        var closed = false;
        [heroStack, stack].forEach(function (p) {
            p.uncap(function (c) { return c.remId.indexOf("srv:") === 0 && !live[c.remId.slice(4)]; });
            for (var r = p.count - 1; r >= 0; r--) {
                if (p.goneAt(r))
                    continue;
                var c = p.cardAt(r);
                var rid = c && c.parent ? String(c.parent.remId || "") : "";
                if (rid.indexOf("srv:") === 0 && !live[rid.slice(4)]) {
                    p.closeKey(p.keyAt(r), "over");
                    closed = true;
                }
            }
        });
        if (closed)
            root._alarmTell();
    }
    Connections {
        target: Sys
        function onRenotified(serverId, summary, body, appName, oldSummary, critical, words) {
            root.replace({ id: serverId, remId: "", summary: summary, body: body, appName: appName,
                           urgency: critical ? "critical" : "normal", at: Date.now() }, oldSummary, critical, words);
        }
    }
    function replace(card, oldSummary, critical, words) {
        var w = root._waiting;
        for (var j = w.length - 1; j >= 0; j--) {
            if (w[j].card.id !== card.id)
                continue;
            w[j].card = card;
            w[j].crit = critical;
            return;
        }
        // held back (Do Not Disturb, a muted app): what is up still follows, nothing new opens
        var may = Sys.mayToast(card.appName, card.summary, card.body, critical);
        var up = root._cardOf(card.id);
        if (up) {
            root._about(card.id, function () {
                // Changed where it stands, when it is still the same kind of card under the same name. Otherwise the
                // old card leaves and a new one comes.
                var home = root.answerable(card) ? heroStack : stack, c = up.card;
                if (home === up.stack && card.summary === c.summary && critical === (c.urgency === "critical")) {
                    var r = root.resolve(card.summary, card.appName, "");
                    c.body = card.body;
                    // only when they are others: drawing them anew on every tick would lose a press that is on its way
                    if (r.acts.length !== c.actions.length || r.acts.some(function (a, i) { return a !== c.actions[i]; }))
                        c.actions = r.acts;
                    c.iconSrc = r.iconSrc;
                    c.replyable = r.canReply;
                    c.replyHint = r.replyHint;
                    c.parent.defaultAct = r.defaultAct;     // what a click on the card itself does
                    return;
                }
                up.stack.closeKey(up.stack.keyAt(up.row), may ? "moved" : "time");
                if (!may)
                    return;
                var at = root.place(card);
                if (critical)
                    root.alarm(at, card.appName, card.summary, card.body);
            });
            return;
        }
        if (!may)
            return;
        var away = root._away[card.id], stays = away ? root._staysAway(card, away, critical) : false;
        if (away)
            away.critical = critical;
        if (stays)
            return;
        var s = root._staged;
        // the same words: nothing to tell again, unless it is on the bar and now has something to press
        if (!words && !(s && s.id === card.id && root._about(card.id, function () { return root.answerable(card); })))
            return;
        if (s && s.id === card.id) {
            root._staged = null;
            if (card.summary !== oldSummary || critical || !words)
                Prefs.stageNoteGone(oldSummary);
        }
        root._waiting = root._waiting.concat([{ card: card, server: true, may: root.stageMay("", null), crit: critical }]);
        decideLater.restart();
    }

    // ── which notifications the bar's stage may take (T-0030) ───────────────
    // Only the everyday kind: nothing to press, nothing to answer, not urgent, and a bar in view to show
    // it on. Everything else is a card, as before. Either way it is in the notification panel's history.
    property var _staged: null
    // arrivals waiting one turn for their answer: [{ card, server, may, crit }]
    property var _waiting: []
    Timer { id: decideLater; interval: 0; repeat: false; onTriggered: root._decide() }
    function _decide() {
        var w = root._waiting;
        root._waiting = [];
        for (var i = 0; i < w.length; i++)
            root._about(w[i].card.id, function () {
                var c = w[i].card;
                if (c.id > 0 && !root._lookup(c.summary, c.appName))
                    return;
                if (!w[i].crit && w[i].may && root.stagePassive(c.summary, c.appName, w[i].server)) {
                    root._staged = root._noted = { id: c.id, summary: c.summary, body: c.body, appName: c.appName };
                    Prefs.stageNote(c.appName, c.summary, c.body);
                } else {
                    root._staged = null;
                    var at = root.place(c);
                    if (w[i].crit)
                        root.alarm(at, c.appName, c.summary, c.body);
                }
            });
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
        if (!(c.id > 0))
            return { stack: st, key: st.push(c), server: 0 };
        delete root._away[c.id];
        var key = st.push(Object.assign({}, c, { remId: root._serverKey(c.id) }));
        var up = root._cardOf(c.id);
        if (up)
            up.card.replySent.connect(function (text) { root._replyTo(c.id, text); });
        return { stack: st, key: key, server: c.id };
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
    property var _alarms: []            // [{ id, server, stack, key, app, title, body }], oldest first
    property int _alarmSeq: 0
    function alarm(at, app, title, body) {
        if (!at)
            return;
        root._alarmSeq = root._alarmSeq + 1;
        root._alarms = root._alarms.concat([{ id: root._alarmSeq, server: at.server || 0, stack: at.stack, key: at.key, app: String(app || ""),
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
        // PRP-0055: supervisor / shell system notices pushed directly as a corner toast card
        function system(summary: string, body: string): string {
            stack.push({ summary: summary, body: body, appName: "Nyxus", urgency: "normal", at: Date.now() });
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
        anchors.bottomMargin: root.atTop ? 0 : Theme.bloomPad + stack.lift
        property real lift: root.liftTo
        // a pile with nothing in it is simply there already when its first card comes
        Behavior on lift { enabled: stack.count > 0; NumberAnimation { duration: root.still ? 0 : Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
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
        WlrLayershell.keyboardFocus: heroStack.hovered || heroStack.replies > 0 ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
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
