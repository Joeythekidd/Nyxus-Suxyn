pragma ComponentBehavior: Bound
// Nyxus Suxyn — THE TOAST STACK (redesign build phase, 2026-11-28).
//
// The cards, the stack behaviour and its input, lifted out of Toasts.qml unchanged in behaviour so
// the harness can run the REAL code (Toasts.qml is a layer-shell PanelWindow, which the headless
// harness cannot map). Toasts.qml keeps the window, the settings, the Sys connections and the
// server-object lookups, and feeds this item through `push()`, `host` and a few properties.
//
// Kept exactly as the old Toasts.qml had them (comments there carry the history):
//   · every card is keyed by a monotonic `key`; everything closes BY KEY, never by delegate index
//   · a card GROWS into the stack and COLLAPSES out of it (`hFactor`), and its row is removed only
//     after the collapse (no snap), with a fresh closure per row (the 11-18 Qt.callLater fix)
//   · the cap closes the OLDEST live card, and "+N more waiting" says how many of those still wait
//   · a mouse that is used on the stack pauses every card's dwell (`held`); critical cards never run one
//   · a card is resolved (icon, actions, default action) one event-loop turn after it exists,
//     because the server object is not in Sys.notifications yet inside the signal
//   · this surface never calls dismiss()/expire() on the server notification: closing a card
//     removes only the card; the flyout keeps the record. Invoking an ACTION is the user
//     answering the notification and is the one thing that touches the server object.
//   · the right-click menu: Dismiss · Dismiss all · Mute <app> · Notification settings…
// New (INTERACTION_GAPS.md §16): Esc dismisses the NEWEST live card. The key reaches this item when
// the toast window holds keyboard focus (Toasts.qml asks for it on demand); `dismissNewest()` is
// also callable directly.
import QtQuick
import QtQuick.Layouts

Item {
    id: stack

    // ── fed by the host ─────────────────────────────────────────────────────────────────────
    // host.resolve(summary, appName, remId) -> { iconSrc, acts, defaultAct }. acts are objects
    // with `text` and `invoke()` (a server NotificationAction, or a Reminders snooze closure).
    property var host: null
    property var screen: null           // the window's screen, for Menu.openAtPointer
    property bool atLeft: false
    property bool atTop: false
    property int cardW: 380
    property int stayMs: 6000
    property int maxCards: 3
    property bool wantDwellBar: true
    property bool still: false

    // ── state ───────────────────────────────────────────────────────────────────────────────
    readonly property int count: toastModel.count
    property int seq: 0
    // what the cap has closed since the stack was last empty and nobody has seen or ended since: [{ remId, progId, summary }]
    property var capped: []
    readonly property int overflow: stack.capped.length
    property bool hovered: false        // the pointer is anywhere over the stack (the window asks for the keyboard on it, for Esc)
    // T-0249 · WHAT HOLDS THE CARDS. Every dwell used to pause for as long as the pointer was over the stack, and with a mouse
    // that was put down on a card that was for good (the owner: "they dont go away"; tests/test_t0249_notices_window.py). So the
    // cards are held by a pointer that MOVES on them, and once it has been lying still for `restMs` the countdown goes on from
    // where it stood. A card that comes up under a mouse that only gets a nudge is not held at all.
    readonly property bool held: stack._used
    property int restMs: 30000
    property bool _used: false          // it has moved here since it came, and not longer ago than restMs
    property point _lay: Qt.point(-1, -1)   // where on the SCREEN it was lying (y from the edge the window hangs from); (-1, -1) = not known yet
    property point _told: Qt.point(-1, -1)  // the last place in the window that was told
    // A place that is told is not a mouse that moved (VER-0653: a still mouse held a card for good). The same place is told again and
    // again: by Qt while a card is animated, by the compositor when the Rooms map comes up. And the window is as tall as its cards
    // and hangs from one edge, so a card that comes or goes gives a mouse that lies still another place in the window, though not
    // on the screen.
    function _pointer(p) {
        if (p.x === stack._told.x && p.y === stack._told.y)
            return;
        stack._told = p;
        var at = Qt.point(p.x, stack.atTop ? p.y : p.y - stack._winH);
        if (stack._lay.x < 0) {
            stack._lay = at;
            return;
        }
        // a nudge of the table is not a hand on the mouse; once there is one, every step counts
        if (Math.abs(at.x - stack._lay.x) + Math.abs(at.y - stack._lay.y) < (stack._used ? 1 : Theme.s2))
            return;
        stack._lay = at;
        stack._used = true;
        restTimer.restart();
    }
    function _pointerGone() {
        goneTimer.stop();
        restTimer.stop();
        stack._used = false;
        stack._lay = Qt.point(-1, -1);      // not _told: Qt can tell the old place once more after the window has changed
    }
    // A card that goes makes the window smaller, and the compositor then takes the pointer off it and puts it back a few
    // milliseconds later (6 measured). A mouse that is in use has gone only when it stays away.
    onHoveredChanged: {
        if (stack.hovered)
            goneTimer.stop();
        else if (stack._used)
            goneTimer.restart();
        else
            stack._pointerGone();
    }
    Timer { id: goneTimer; interval: 250; onTriggered: stack._pointerGone() }
    readonly property real _winH: stack.Window.height
    on_WinHChanged: if (!stack._used) stack._lay = Qt.point(-1, -1)
    Timer { id: restTimer; interval: stack.restMs; onTriggered: stack._used = false }
    // the last card has gone, and the window with it: whatever was still thought to be over it is not
    onCountChanged: if (stack.count === 0) { stack.hovered = false; stack._pointerGone(); }
    property int replies: 0             // T-0218: open reply fields: the window keeps the keyboard for them when the pointer leaves

    // A card has left. why: "cap" (no room), "time" (its dwell ran out), "moved" (the host shows it again elsewhere),
    // "over" (its question was settled elsewhere), "person" (everything else: closed, swiped, Esc, the menu, or answered).
    signal cardLeft(string remId, string summary, bool critical, string why)

    function ms(v) { return stack.still ? 0 : v }

    implicitWidth: stack.cardW
    implicitHeight: col.implicitHeight
    width: stack.cardW
    height: col.implicitHeight

    ListModel { id: toastModel }

    // ── the record ──────────────────────────────────────────────────────────────────────────
    // n: { summary, body, appName, urgency, remId, at }. Returns the new card's key.
    function push(n) {
        stack.seq = stack.seq + 1;
        var key = stack.seq;
        var rem = String(n.remId || ""), prog = String(n.progId || "");
        stack.uncap(function (c) { return (rem !== "" && c.remId === rem) || (prog !== "" && c.progId === prog); });
        toastModel.append({
            key: key,
            summary: String(n.summary || ""),
            body: String(n.body || ""),
            appName: String(n.appName || ""),
            urgency: n.urgency === "critical" ? "critical" : "normal",
            remId: rem,
            progId: prog,
            progress: n.progress !== undefined ? n.progress : -2,
            gone: false,
            at: n.at !== undefined ? n.at : Date.now()
        });
        stack.capStack();
        return key;
    }
    // Sys emits `urgent` right after `notified` for the same arrival: mark the newest row critical.
    function markNewestCritical() {
        if (toastModel.count > 0)
            toastModel.setProperty(toastModel.count - 1, "urgency", "critical");
    }

    // ── a task card (Store install / update): one card per id, updated in place ──────────────
    // value: -1 busy, 0..1 share, -2 finished (the bar goes, the card then leaves on its own dwell),
    // -3 the card leaves at once (the caller shows its own result, if any; Nearby Share does).
    // cancel: optional function; it becomes a Cancel button that does NOT close the card.
    property var progCancels: ({})
    property var progMuted: ({})
    function rowForProg(id) {
        for (var i = 0; i < toastModel.count; i++)
            if (toastModel.get(i).progId === id && !toastModel.get(i).gone)
                return i;
        return -1;
    }
    function progress(id, summary, body, value, cancel) {
        id = String(id);
        if (value === -3) {       // the task ended and has nothing to say of its own: the card just leaves
            var mc = stack.progCancels;
            delete mc[id];
            stack.progCancels = mc;
            var r = stack.rowForProg(id);
            if (r >= 0) {
                toastModel.setProperty(r, "progress", -2);      // finished first, so closing it mutes nothing
                stack.closeKey(toastModel.get(r).key, "over");
            }
            stack.uncap(function (c) { return c.progId === id; });
            delete stack.progMuted[id];        // after closeKey, which mutes a busy card
            return;
        }
        // closed by hand while it ran: stay quiet until the result, which always shows
        if (stack.progMuted[id] && value !== -2) return;
        if (value === -2) delete stack.progMuted[id];
        var m = stack.progCancels;
        if (cancel) m[id] = cancel; else if (value === -2) delete m[id];
        stack.progCancels = m;
        var i = stack.rowForProg(id);
        if (i < 0) {
            stack.push({ summary: summary, body: body, appName: String(id).indexOf("phone-") === 0 ? "Phone" : "Store", progId: id, progress: value });
            return;
        }
        toastModel.setProperty(i, "summary", String(summary));
        toastModel.setProperty(i, "body", String(body || ""));
        toastModel.setProperty(i, "progress", value);
        var c = stack.cardAt(i);
        if (c && value === -2) c.actions = [];
    }
    function rowFor(key) {
        for (var i = 0; i < toastModel.count; i++)
            if (toastModel.get(i).key === key)
                return i;
        return -1;
    }
    function liveKeys() {
        var keys = [];
        for (var i = 0; i < toastModel.count; i++)
            if (!toastModel.get(i).gone)
                keys.push(toastModel.get(i).key);
        return keys;
    }
    // Start the collapse. Idempotent: a card the cap already closed cannot be closed twice.
    function closeKey(key, why) {
        var i = stack.rowFor(key);
        if (i < 0 || toastModel.get(i).gone)
            return;
        var r = toastModel.get(i), was = { remId: r.remId, progId: r.progId, summary: r.summary }, critical = r.urgency === "critical";
        if (r.progId !== "" && r.progress > -1.5)
            stack.progMuted[r.progId] = true;
        toastModel.setProperty(i, "gone", true);
        if (why === "cap")
            stack.capped = stack.capped.concat([was]);
        stack.cardLeft(was.remId, was.summary, critical, why || "person");
    }
    // What the cap took waits no longer: it has a card again, or it is over. `which` says of each one whether that is so.
    function uncap(which) {
        var left = stack.capped.filter(function (c) { return !which(c); });
        if (left.length !== stack.capped.length)
            stack.capped = left;
    }
    // Called by a row when its collapse has finished playing.
    function dropKey(key) {
        var i = stack.rowFor(key);
        if (i >= 0)
            toastModel.remove(i);
        if (toastModel.count === 0 && stack.capped.length > 0)
            stack.capped = [];
    }
    // Close the OLDEST live card, never the newest arrival.
    function capStack() {
        var live = stack.liveKeys();
        var n = 0;
        while (live.length - n > stack.maxCards) {
            stack.closeKey(live[n], "cap");
            n = n + 1;
        }
    }
    // a card whose question has been answered elsewhere (Nearby Share: the offer was accepted in Settings,
    // or timed out) leaves by itself instead of sitting there with dead buttons
    function closeBySummary(summary) {
        var s = String(summary);
        for (var i = 0; i < toastModel.count; i++) {
            var r = toastModel.get(i);
            if (!r.gone && r.summary === s && r.progId === "")
                stack.closeKey(r.key, "over");
        }
        stack.uncap(function (c) { return c.summary === s && c.progId === ""; });
    }
    function closeAllCards() {
        var keys = stack.liveKeys();
        for (var k = 0; k < keys.length; k++)
            stack.closeKey(keys[k]);
    }
    // Esc: the newest live card (the last row; for a bottom corner it is the one nearest the corner).
    function dismissNewest() {
        var keys = stack.liveKeys();
        if (keys.length > 0)
            stack.closeKey(keys[keys.length - 1]);
        return keys.length > 0;
    }
    function invoke(a) {
        if (!a)
            return;
        try {
            a.invoke();
        } catch (e) {
            // The app went away between the card appearing and the click. The record stays in the flyout.
        }
    }

    // Dismiss only closes THE CARD. Mute uses the per-app switch Settings > Notifications already has
    // (Sys.setAppNotifyRule "allow"): the app stops interrupting, its notifications are still recorded.
    function menuFor(key, appName) {
        var rows = [
            { label: qsTr("Dismiss"), action: function () { stack.closeKey(key); } },
            { label: qsTr("Dismiss all"), action: function () { stack.closeAllCards(); } }
        ];
        if (appName && appName.length > 0)
            rows.push({ label: qsTr("Mute %1").arg(appName),
                        action: function () {
                            Sys.setAppNotifyRule(appName, "allow", false);
                            stack.closeKey(key);
                        } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Notification settings…"),
                    action: function () { Bus.openSettings("notifications"); } });
        return rows;
    }

    HoverHandler {
        id: over
        onHoveredChanged: stack.hovered = over.hovered && stack.count > 0
        onPointChanged: {
            if (!over.hovered || stack.count === 0)
                return;
            stack.hovered = true;
            stack._pointer(over.point.scenePosition);
        }
    }
    Keys.onEscapePressed: function (e) { e.accepted = stack.dismissNewest(); }

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: stack.atTop ? undefined : parent.bottom
        anchors.top: stack.atTop ? parent.top : undefined
        spacing: Theme.s4

        // ── the overflow pill, at the far end of the stack from the corner ───────────────
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: stack.overflow > 0 ? Theme.s8 : 0
            visible: stack.overflow > 0
            RoseFace {
                small: true; still: true; spillA: 0; roseRadius: height / 2
                anchors.right: stack.atLeft ? undefined : parent.right
                anchors.left: stack.atLeft ? parent.left : undefined
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.s7
                width: Math.ceil(pillText.implicitWidth) + Theme.s5 * 2
                radius: height / 2
                color: Theme.soften(Theme.elevated, 0.90)
                border.width: 1
                border.color: Theme.soften(Theme.seamInk, Theme.aBorder)
                Rectangle { visible: Theme.mxBleed; anchors.fill: parent; radius: height / 2; antialiasing: true; color: "transparent"      // T-0218: the family's line round it
                    border.width: Theme.hair; border.color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
                Text {
                    id: pillText
                    anchors.centerIn: parent
                    text: qsTr("+%1 more waiting").arg(stack.overflow)
                    color: Theme.swBody
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
            }
        }

        Repeater {
            id: rep
            model: toastModel

            delegate: Item {
                id: slot
                required property int key
                required property string summary
                required property string body
                required property string appName
                required property string urgency
                required property bool gone
                required property string remId
                required property string progId
                required property real progress
                required property real at

                readonly property bool lit: slot.urgency === "critical"
                property bool shown: false
                property var defaultAct: null
                readonly property alias card: tc

                // 0 before the entrance, 1 while alive, 0 again through the collapse.
                property real hFactor: (slot.shown && !slot.gone) ? 1 : 0
                // The SPACE animates, never the card: opening makes room while the whole card fades and
                // rises (no clip); closing fades the card first, then the space collapses under it.
                Behavior on hFactor {
                    SequentialAnimation {
                        PauseAnimation { duration: slot.gone ? stack.ms(Theme.durSink) : 0 }
                        NumberAnimation {
                            duration: stack.ms(slot.gone ? Theme.durSink : Theme.durOpen)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: slot.gone ? Theme.curveSink : Theme.curveRise
                        }
                    }
                }
                Layout.fillWidth: true
                Layout.preferredHeight: Math.round(tc.height * slot.hFactor)
                implicitWidth: stack.cardW
                // never clipped: the card itself is not revealed by height, only faded and moved
                clip: false

                Timer {
                    interval: stack.ms(Theme.durSink) * 2 + 40   // fade, then the space collapse
                    running: slot.gone
                    onTriggered: {
                        const k = slot.key;
                        Qt.callLater(function () { stack.dropKey(k); });
                    }
                }

                Component.onCompleted: slot.shown = true

                // the sender's icon and actions, one event-loop turn after the card exists
                Timer {
                    interval: 0
                    repeat: false
                    running: true
                    onTriggered: {
                        if (slot.progId !== "") {
                            tc.actions = stack.progCancels[slot.progId] ? [{ text: qsTr("Cancel"), invoke: stack.progCancels[slot.progId] }] : [];
                            return;
                        }
                        if (!stack.host)
                            return;
                        var r = stack.host.resolve(slot.summary, slot.appName, slot.remId);
                        if (!r)
                            return;
                        tc.iconSrc = r.iconSrc || "";
                        tc.actions = r.acts || [];
                        tc.replyable = r.canReply === true;
                        tc.replyHint = r.replyHint || "";
                        slot.defaultAct = r.defaultAct || null;
                    }
                }

                ToastCard {
                    id: tc
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: implicitHeight

                    summary: slot.summary
                    body: slot.body
                    appName: slot.appName
                    at: slot.at
                    urgency: slot.urgency
                    stayMs: stack.stayMs
                    running: slot.shown && !slot.lit && !slot.gone && slot.progress < -1.5
                    progress: slot.progress
                    paused: stack.held
                    showDwell: stack.wantDwellBar
                    still: stack.still
                    atLeft: stack.atLeft

                    // the entrance: fade + rise (Theme.durOpen, curveRise, no bounce); the exit: fade and sink
                    opacity: (slot.shown && !slot.gone) ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: stack.ms(slot.gone ? Theme.durSink : Theme.durOpen); easing.type: Easing.BezierSpline; easing.bezierCurve: slot.gone ? Theme.curveSink : Theme.curveRise } }
                    transform: Translate {
                        // T-0045 (PRP-0063): a top pile's card comes DOWN into place; a bottom pile's still rises
                        y: (slot.shown || stack.still) ? 0 : (stack.atTop ? -Theme.openRisePx : Theme.openRisePx)
                        Behavior on y { NumberAnimation { duration: stack.ms(Theme.durOpen); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveRise } }
                    }

                    // Clicking the card does what the sender asked for, then closes THE CARD.
                    onActivated: {
                        stack.invoke(slot.defaultAct);
                        stack.closeKey(slot.key);
                    }
                    onCloseRequested: function (how) { stack.closeKey(slot.key); }
                    onReplyOpenChanged: stack.replies += tc.replyOpen ? 1 : -1
                    Component.onDestruction: if (tc.replyOpen) stack.replies -= 1
                    onReplySent: function (text) {
                        if (stack.host && stack.host.sendReply) stack.host.sendReply(slot.summary, slot.appName, text);
                        stack.closeKey(slot.key);
                    }
                    onActionTriggered: function (index) {
                        stack.invoke(tc.actions[index]);
                        if (slot.progId === "") stack.closeKey(slot.key);
                    }
                    onMenuRequested: function (x, y) {
                        Menu.openAtPointer(stack.menuFor(slot.key, slot.appName), stack.screen,
                                           slot.appName || qsTr("Notification"), x, y);
                    }
                    onExpired: stack.closeKey(slot.key, "time")
                }
            }
        }
    }

    // for the harness test
    function cardAt(i) { var s = rep.itemAt(i); return s ? s.card : null; }
    function keyAt(i) { return i >= 0 && i < toastModel.count ? toastModel.get(i).key : -1; }
    function goneAt(i) { return i >= 0 && i < toastModel.count ? toastModel.get(i).gone : true; }
}
