// Nyxus Suxyn — the WINDOW SWITCHER (Alt+Tab).   audit batch 3 · A2 · 2026-12-02
//
// Hold Alt, tap Tab: a card per open window, most recently used first, with the window's own live picture.
// Tab / Shift+Tab step, letting go of Alt goes to the selected window, Esc puts everything back.
//   Alt+`            the same, for the windows of the app you are in (macOS Cmd+`)
//   Ctrl+Alt+Tab     the switcher stays open after you let go: arrows, Enter, Esc
//   arrows           move between cards (Up / Down change row)     Home / End   first / last
//   Enter, Space     go to the selected window                     Delete       close the selected window
//   mouse            point to select, click to go, middle-click or the ✕ to close, click outside to cancel
// Windows on the desktop you are on come first, then the other desktops, then the minimised ones.
//
// The Tab presses arrive from the compositor's binds (`nyxus-alttab next|prev|…` → qs ipc), because Alt+Tab is
// a compositor chord. Letting go of Alt is seen twice on purpose: by this surface (it holds the keyboard while
// it is up) and by a compositor release bind (`nyxus-alttab release`) for the tap that is over before the
// surface has the keyboard. Both end in commit(), which only acts once.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick

Scope {
    id: root

    // ── switches (Settings › Windows) ────────────────────────────────────
    readonly property bool enabledSetting: SettingsStore.boolValue("alttab_on", true)
    readonly property bool thumbsOn: SettingsStore.boolValue("alttab_thumbs", true)
    readonly property bool allDesktops: SettingsStore.boolValue("alttab_all_desktops", true)

    // ── state ────────────────────────────────────────────────────────────
    property bool open: false           // the switcher is running (the surface holds the keyboard)
    property bool reveal: false         // …and its cards are showing (a quick tap never shows them)
    property bool sticky: false
    property string appFilter: ""       // a window class: only that app's windows
    property var items: []
    property int sel: 0
    property int commits: 0
    property string lastBy: ""        // what ended the last switch: alt-key | release-bind | enter | click | cancel
    readonly property var cur: (root.sel >= 0 && root.sel < root.items.length) ? root.items[root.sel] : null

    // on the screen you are working on
    property var targetScreen: null
    function _aimScreen() {
        var m = WinCtl.focusedMon();
        var all = Quickshell.screens;
        for (var i = 0; m && i < all.length; i++)
            if (all[i].name === m.name) { if (root.targetScreen !== all[i]) root.targetScreen = all[i]; return; }
    }

    function iconFor(w) {
        if (w.cls.toLowerCase() === "org.quickshell") {
            var own = WinCtl.owners[w.address];
            if (own && own.iconName) return own.iconName;
            var k = Tasks.qsTitleKey(w.title);
            if (k.length) return Tasks.qsIconFor(k);
        }
        var de = DesktopEntries.heuristicLookup(w.cls);
        if (de && de.icon) return de.icon;
        return w.cls.length ? w.cls.toLowerCase() : "application-x-executable";
    }
    function appFor(w) {
        if (w.cls.toLowerCase() === "org.quickshell") {
            var k = Tasks.qsTitleKey(w.title);
            if (k.length) return k.charAt(0).toUpperCase() + k.slice(1);
            return "Nyxus";
        }
        var de = DesktopEntries.heuristicLookup(w.cls);
        return (de && de.name) ? de.name : w.cls;
    }
    // the app a window belongs to, for Alt+`: Nyxus windows are one process, so the title's app word decides
    function appKey(w) {
        if (w.cls.toLowerCase() === "org.quickshell") return "qs:" + Tasks.qsTitleKey(w.title);
        return w.cls.toLowerCase();
    }

    function build() {
        var m = WinCtl.focusedMon();
        var here = m ? m.wsId : 0;
        var a = [], b = [], c = [];
        for (var i = 0; i < WinCtl.mru.length; i++) {
            var w = WinCtl.byAddr[WinCtl.mru[i]];
            if (!w || w.w <= 0) continue;
            if (w.special && !w.mini) continue;                 // scratchpads are not windows you switch to
            if (root.appFilter !== "" && root.appKey(w) !== root.appFilter) continue;
            var onCur = !w.mini && w.wsId === here;
            if (!onCur && !root.allDesktops) continue;
            var it = {
                address: w.address, title: w.title.length ? w.title : root.appFor(w), cls: w.cls,
                app: root.appFor(w), icon: root.iconFor(w), wsId: w.wsId, mini: w.mini, onCur: onCur,
                ratio: (w.h > 0 ? Math.max(0.6, Math.min(2.4, w.w / w.h)) : 1.6)
            };
            (onCur ? a : (w.mini ? c : b)).push(it);
        }
        return a.concat(b, c);
    }
    function _keep(list, address) {
        for (var i = 0; i < list.length; i++)
            if (list[i].address === address) return i;
        return -1;
    }

    // dir: +1 / -1. kind: "" (all windows) | "app" (this app's windows) | "sticky"
    function step(dir, kind) {
        if (!root.enabledSetting) return "off";
        if (!WinCtl.haveHypr) return "no compositor";
        if (root.open) {
            if (!root.items.length) return "empty";
            root.sel = (root.sel + dir + root.items.length) % root.items.length;
            root.reveal = true;
            return "step " + root.sel;
        }
        root.sticky = (kind === "sticky");
        root.appFilter = "";
        if (kind === "app") {
            var aw = WinCtl.byAddr[WinCtl.activeAddr];
            if (!aw) return "empty";
            root.appFilter = root.appKey(aw);
        }
        var list = root.build();
        if (!list.length) return "empty";
        root.items = list;
        // the first card is the window you are in; the first Tab goes to the one before it
        var inFirst = list[0].address === WinCtl.activeAddr && list[0].onCur;
        if (dir > 0) root.sel = inFirst ? Math.min(1, list.length - 1) : 0;
        else root.sel = list.length - 1;
        root.ptrArmed = false;
        root.sawAlt = false;
        root._aimScreen();
        root.reveal = root.sticky;
        root.open = true;
        revealTimer.restart();
        // the snapshot may be a moment old: re-read, keep the selection on the same window
        WinCtl.sync(function () {
            if (!root.open) return;
            var keep = root.cur ? root.cur.address : "";
            var fresh = root.build();
            if (!fresh.length) { root.cancel(); return; }
            var at = root._keep(fresh, keep);
            root.items = fresh;
            root.sel = at >= 0 ? at : Math.min(root.sel, fresh.length - 1);
        });
        return "open " + list.length;
    }
    function commit(by) {
        if (!root.open) return "closed";
        root.lastBy = by || "ipc";
        var it = root.cur;
        root._shut();
        root.commits++;
        if (it) { goTo.address = it.address; goTo.tries = 0; goTo.restart(); }
        return it ? "go " + it.address : "none";
    }
    // letting go of Alt: ends the switcher unless it was opened to stay
    function release(by) {
        if (!root.open) return "closed";
        if (root.sticky) return "sticky";
        return root.commit(by || "release-bind");
    }
    function cancel() {
        if (!root.open) return "closed";
        root.lastBy = "cancel";
        root._shut();
        return "cancelled";
    }
    function _shut() {
        revealTimer.stop();
        root.open = false;
        root.reveal = false;
        root.sticky = false;
    }
    function closeSel() {
        var it = root.cur;
        if (!it) return;
        WinCtl.close(it.address);
        var left = root.items.filter(function (x) { return x.address !== it.address; });
        if (!left.length) { root.cancel(); return; }
        root.items = left;
        root.sel = Math.min(root.sel, left.length - 1);
    }
    function stateJson() {
        return JSON.stringify({ open: root.open, reveal: root.reveal, sticky: root.sticky, n: root.items.length,
                                sel: root.sel, title: root.cur ? root.cur.title : "", address: root.cur ? root.cur.address : "",
                                app: root.appFilter, commits: root.commits, by: root.lastBy, keys: root.gotKeys,
                                order: root.items.map(function (x) { return x.title; }) });
    }

    Timer { id: revealTimer; interval: 90; onTriggered: if (root.open) root.reveal = true }
    // Go to the window once this surface has let the keyboard go (the compositor will not hand the keyboard to
    // a window while a layer holds it), then check that it took and ask once more if it did not.
    Timer {
        id: goTo
        property string address: ""
        property int tries: 0
        interval: 45
        onTriggered: {
            WinCtl.focus(goTo.address);
            if (goTo.tries < 2) {
                goTo.tries++;
                verify.restart();
            }
        }
    }
    Timer {
        id: verify
        interval: 160
        onTriggered: WinCtl.sync(function () {
            if (!root.open && goTo.address !== "" && WinCtl.byAddr[goTo.address]
                    && WinCtl.activeAddr !== goTo.address)
                goTo.restart();
        })
    }
    // a window that closes while the switcher is up leaves its card
    Connections {
        target: WinCtl
        function onWinsChanged() {
            if (!root.open) return;
            var keep = root.cur ? root.cur.address : "";
            var gone = false;
            for (var i = 0; i < root.items.length; i++)
                if (!WinCtl.byAddr[root.items[i].address]) { gone = true; break; }
            if (!gone) return;
            var fresh = root.build();
            if (!fresh.length) { root.cancel(); return; }
            var at = root._keep(fresh, keep);
            root.items = fresh;
            root.sel = at >= 0 ? at : Math.min(root.sel, fresh.length - 1);
        }
    }

    // ── layout: rows of cards, each as wide as its window is, centred ────
    readonly property int maxW: Math.max(480, view.width - 2 * Theme.s10 - 2 * root.pad)
    readonly property int pad: Theme.s7
    readonly property int gap: Theme.s5
    readonly property int headH: 30
    // the card picture height steps down until everything fits in three rows
    readonly property var lay: {
        var its = root.items, n = its.length;
        var sizes = [168, 140, 116, 96, 80];
        var best = null;
        for (var s = 0; s < sizes.length; s++) {
            var th = sizes[s];
            var rows = [], row = [], x = 0;
            for (var i = 0; i < n; i++) {
                var cw = Math.round(Math.max(th * 1.0, Math.min(th * 2.0, th * its[i].ratio))) + 2 * Theme.s3;
                if (row.length && x + cw > root.maxW) { rows.push({ cells: row, w: x - root.gap }); row = []; x = 0; }
                row.push({ i: i, x: x, w: cw });
                x += cw + root.gap;
            }
            if (row.length) rows.push({ cells: row, w: x - root.gap });
            best = { th: th, rows: rows };
            if (rows.length <= 3) break;
        }
        if (!best) return { th: 168, cells: [], w: 0, h: 0, rowOf: [] };
        var cardH = best.th + root.headH + 2 * Theme.s3;
        var W = 0;
        for (var r = 0; r < best.rows.length; r++) W = Math.max(W, best.rows[r].w);
        var cells = [], rowOf = [];
        for (r = 0; r < best.rows.length; r++) {
            var off = Math.round((W - best.rows[r].w) / 2);
            for (var k = 0; k < best.rows[r].cells.length; k++) {
                var c = best.rows[r].cells[k];
                cells[c.i] = { x: off + c.x, y: r * (cardH + root.gap), w: c.w, h: cardH, row: r };
                rowOf[c.i] = r;
            }
        }
        return { th: best.th, cells: cells, w: W, h: best.rows.length * cardH + Math.max(0, best.rows.length - 1) * root.gap,
                 rowOf: rowOf, rows: best.rows.length };
    }
    function moveRow(dy) {
        var L = root.lay, me = L.cells[root.sel];
        if (!me) return;
        var want = me.row + dy;
        if (want < 0 || want >= L.rows) return;
        var mid = me.x + me.w / 2, best = -1, bd = 1e9;
        for (var i = 0; i < L.cells.length; i++) {
            if (!L.cells[i] || L.cells[i].row !== want) continue;
            var dd = Math.abs(L.cells[i].x + L.cells[i].w / 2 - mid);
            if (dd < bd) { bd = dd; best = i; }
        }
        if (best >= 0) root.sel = best;
    }

    // ── the pointer only counts once it has actually moved ───────────────
    property bool ptrArmed: false
    property real ptrX0: -1
    property real ptrY0: -1
    property bool sawAlt: false
    property bool gotKeys: false        // the key surface has the keyboard (so the modifier state we see is current)
    // The switcher surface is mapped only once the keyboard is ours (or 70 ms have passed): the pointer event it
    // gets as it appears under the pointer then carries the CURRENT modifiers, which is how a tap that was over
    // before the keyboard arrived is noticed (see the hover handler below).
    property bool viewUp: false
    onGotKeysChanged: if (root.gotKeys && root.open) root.viewUp = true
    onOpenChanged: {
        root.ptrX0 = -1; root.ptrY0 = -1;
        if (root.open) { keys.forceActiveFocus(); viewWait.restart(); }
        else { root.gotKeys = false; root.viewUp = false; viewWait.stop(); }
    }
    Timer { id: viewWait; interval: 70; onTriggered: if (root.open) root.viewUp = true }


    // ── the keyboard ─────────────────────────────────────────────────────
    // A one-pixel surface that is ALWAYS mapped and takes the keyboard only while the switcher runs. Flipping the
    // keyboard mode of a surface that already exists is one protocol round trip; mapping the full-screen switcher
    // first would take a configure cycle and a first frame — long enough for a quick Alt+Tab tap to be over
    // (Alt already up) before anything could see the release.
    PanelWindow {
        id: catcher
        // Q-010f: mapped again after an unplug closes it (see SurfaceKeeper.qml); without it Alt+Tab had no keys for
        // the rest of the session once the screen it sat on went
        SurfaceKeeper { id: catcherKeep; window: catcher }
        visible: catcherKeep.gen >= 0 && WinCtl.haveHypr && root.enabledSetting
        color: "transparent"
        implicitWidth: 1
        implicitHeight: 1
        exclusiveZone: 0
        exclusionMode: ExclusionMode.Ignore
        anchors { left: true; top: true }
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "nyxus-keys"
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        mask: Region {}

        FocusScope {
            id: keys
            anchors.fill: parent
            focus: true
            onActiveFocusChanged: root.gotKeys = keys.activeFocus && root.open
            Keys.onReleased: function (ev) {
                if (ev.key === Qt.Key_Alt) {
                    root.release("alt-key");
                    ev.accepted = true;
                }
            }
            Keys.onPressed: function (ev) {
                var n = root.items.length;
                if (!root.open || n === 0) return;
                if (ev.modifiers & Qt.AltModifier) root.sawAlt = true;
                switch (ev.key) {
                case Qt.Key_Tab: root.step((ev.modifiers & Qt.ShiftModifier) ? -1 : 1, ""); break;
                case Qt.Key_Backtab: root.step(-1, ""); break;
                case Qt.Key_QuoteLeft: case Qt.Key_AsciiTilde: root.step((ev.modifiers & Qt.ShiftModifier) ? -1 : 1, ""); break;
                case Qt.Key_Right: root.sel = (root.sel + 1) % n; root.reveal = true; break;
                case Qt.Key_Left: root.sel = (root.sel - 1 + n) % n; root.reveal = true; break;
                case Qt.Key_Down: root.moveRow(1); root.reveal = true; break;
                case Qt.Key_Up: root.moveRow(-1); root.reveal = true; break;
                case Qt.Key_Home: root.sel = 0; break;
                case Qt.Key_End: root.sel = n - 1; break;
                case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: root.commit("enter"); break;
                case Qt.Key_Escape: root.cancel(); break;
                case Qt.Key_Delete: root.closeSel(); break;
                default: return;
                }
                ev.accepted = true;
            }
        }

    }

    // ── the switcher ─────────────────────────────────────────────────────
    PanelWindow {
        id: view
        screen: root.targetScreen
        visible: root.open && root.viewUp
        color: "transparent"
        exclusiveZone: 0
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "nyxus-alttab"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        anchors { left: true; right: true; top: true; bottom: true }

        // Everything sits in one item whose hover handler sees every pointer move over the switcher:
        //  • the pointer only counts once it has actually moved — the switcher appears under a resting pointer,
        //    and that must not pick the card it happens to be over;
        //  • a pointer event also carries the keyboard modifiers. If the keyboard is already ours and Alt is not
        //    down, the tap was over before we could see the release: end the switch now instead of staying up.
        Item {
        id: stage
        anchors.fill: parent
        HoverHandler {
            onPointChanged: {
                var q = point.position;
                if (root.open && !root.sticky && root.gotKeys && !(point.modifiers & Qt.AltModifier)) {
                    root.release("pointer-no-alt");
                    return;
                }
                if (root.ptrX0 < 0) { root.ptrX0 = q.x; root.ptrY0 = q.y; return; }
                if (!root.ptrArmed && Math.abs(q.x - root.ptrX0) + Math.abs(q.y - root.ptrY0) > 6) root.ptrArmed = true;
            }
        }

        // the dimmed field; a click on it cancels
        Rectangle {
            anchors.fill: parent
            color: Theme.soften(Theme.void_, 0.46)
            opacity: root.reveal ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.openMs(root.reveal); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(root.reveal) } }
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.cancel()
        }

        // ── the panel ────────────────────────────────────────────────────────
        Item {
            id: panel
            anchors.centerIn: parent
            width: Math.max(360, root.lay.w + 2 * root.pad)
            height: root.lay.h + 2 * root.pad + footer.height + Theme.s5
            opacity: root.reveal ? 1 : 0
            scale: root.reveal ? 1 : 0.97
            Behavior on opacity { NumberAnimation { duration: Theme.openMs(root.reveal); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(root.reveal) } }
            Behavior on scale { NumberAnimation { duration: Theme.openMs(root.reveal); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(root.reveal) } }

            // swallow clicks on the panel itself so they do not cancel
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: false; onClicked: {} }

            // the same stack an app window stands on: opaque floor, glass, swell, edge, seam
            // one-glass-builder-1212: stands on the one shared slab (was its own copy of the floor, paint, swell, edge and seam)
            // No seam under the look (the old seam was Theme.swSoft: no line there) and no mirror edge (it never had one).
            StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; seam: !Theme.mxBleed; mirrorStrength: 0; floorOn: true; floorAlpha: Theme.floorAlpha }
            BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge
            // copper weave: one thin hairline under the top edge, fading out at both ends
            Rectangle {
                visible: !Theme.mxBleed
                anchors.horizontalCenter: parent.horizontalCenter
                y: 1
                width: Math.round(parent.width * 0.42)
                height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Theme.swSoft(Theme.swWeave, 0.0) }
                    GradientStop { position: 0.5; color: Theme.swSoft(Theme.swWeave, 0.75) }
                    GradientStop { position: 1.0; color: Theme.swSoft(Theme.swWeave, 0.0) }
                }
            }

            Item {
                id: field
                x: Math.round((panel.width - root.lay.w) / 2)
                y: root.pad
                width: root.lay.w
                height: root.lay.h

                Repeater {
                    model: root.items
                    delegate: Item {
                        id: cardSlot
                        required property var modelData
                        required property int index
                        readonly property var cell: root.lay.cells[cardSlot.index] || { x: 0, y: 0, w: 200, h: 200 }
                        readonly property bool picked: root.sel === cardSlot.index
                        x: cardSlot.cell.x
                        y: cardSlot.cell.y
                        width: cardSlot.cell.w
                        height: cardSlot.cell.h

                        RoseFace {
                            plain: true; bleedPool: true; roseRadius: Theme.rPlate; on: false; pressed: rfTap1.pressed; hot: cardHov.hovered || cardSlot.picked; litHover: cardSlot.picked ? 0.55 : 0.18
                            edgeInk: cardSlot.picked ? Theme.swSoft(Theme.swWeave, 0.92) : "transparent"; edgeInkW: 2
                            id: card
                            anchors.fill: parent
                            Accessible.role: Accessible.Button
                            Accessible.name: cardSlot.modelData.title
                            Accessible.description: cardSlot.modelData.mini ? qsTr("Minimised")
                                : (cardSlot.modelData.onCur ? cardSlot.modelData.app : qsTr("Desktop %1").arg(cardSlot.modelData.wsId))
                            radius: Theme.r2
                            antialiasing: true
                            color: Theme.swSoft(Theme.swLit5, cardSlot.picked ? 0.16 : (cardHov.hovered ? 0.11 : 0.06))
                            border.width: cardSlot.picked ? 2 : 1
                            border.color: cardSlot.picked ? Theme.swSoft(Theme.swWeave, 0.92)      // copper weave: the selected window
                                                          : Theme.swSoft(Theme.seamInk, 0.7)
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }

                            // header: icon, title, close
                            Item {
                                id: head
                                x: Theme.s3; y: Theme.s3
                                width: parent.width - 2 * Theme.s3
                                height: root.headH - 4
                                Image {
                                    id: headIcon
                                    width: 18; height: 18
                                    anchors.verticalCenter: parent.verticalCenter
                                    sourceSize.width: 36; sourceSize.height: 36
                                    source: Quickshell.iconPath(cardSlot.modelData.icon, "application-x-executable")
                                    fillMode: Image.PreserveAspectFit
                                    layer.enabled: Theme.whiteIcons && String(cardSlot.modelData.icon).indexOf("nyxus-") !== 0; layer.effect: IconWhiten {}
                                }
                                Text {
                                    anchors.left: headIcon.right
                                    anchors.leftMargin: Theme.s3
                                    anchors.right: closeBtn.left
                                    anchors.rightMargin: Theme.s3
                                    anchors.verticalCenter: parent.verticalCenter
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: cardSlot.modelData.title
                                    color: cardSlot.picked ? Theme.swText : Theme.swBody
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption + 1
                                    font.weight: cardSlot.picked ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                                Rectangle {
                                    id: closeBtn
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 20; height: 20; radius: 10
                                    visible: cardHov.hovered || cardSlot.picked
                                    color: Theme.rose && closeHov.hovered ? Theme.swSoft(Theme.swDanger, closeTap.pressed ? 0.30 : 0.18)
                                         : closeHov.hovered ? Theme.swSoft(Theme.swDanger, 0.55) : Theme.soften(Theme.void_, 0.55)
                                    border.width: Theme.rose && closeHov.hovered ? 1 : 0
                                    border.color: Theme.swSoft(Theme.swDanger, 0.56)
                                    NyxIcon { anchors.centerIn: parent; name: "x"; size: 11; color: Theme.swText }
                                    HoverHandler { id: closeHov; cursorShape: Qt.PointingHandCursor }
                                    KitTip { mx: Theme.mx; hovered: closeHov.hovered; text: qsTr("Close window"); alignEnd: true }
                                    TapHandler {
                                        id: closeTap
                                        onTapped: { root.sel = cardSlot.index; root.closeSel(); }
                                    }
                                }
                            }

                            // the window's own picture; its icon until (or unless) the compositor gives one
                            Item {
                                id: thumb
                                x: Theme.s3
                                y: root.headH + Theme.s3 - 2
                                width: parent.width - 2 * Theme.s3
                                height: parent.height - root.headH - 2 * Theme.s3 + 2
                                clip: true
                                readonly property var htop: (root.thumbsOn && root.open) ? WinCtl.topFor(cardSlot.modelData.address) : null
                                readonly property var src: thumb.htop ? thumb.htop.wayland : null
                                property bool has: false
                                RoseFace {
                                    plain: true; bleedPool: true; asWell: true
                                    anchors.fill: parent
                                    radius: 8
                                    color: Theme.soften(Theme.void_, 0.45)
                                    border.width: 1
                                    border.color: Theme.swSoft(Theme.seamInk, 0.35)
                                }
                                // [iconchip-1206] the no-thumbnail app icon is the flat IconChip (decision #95)
                                SetAppIcon {
                                    anchors.centerIn: parent
                                    visible: !thumb.has
                                    size: Math.round(Math.min(56, thumb.height * 0.5))
                                    icon: String(cardSlot.modelData.icon || "")
                                    name: String(cardSlot.modelData.title || cardSlot.modelData.icon || "")
                                    opacity: 0.9
                                }
                                Loader {
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    active: thumb.src !== null
                                    sourceComponent: ScreencopyView {
                                        anchors.centerIn: parent
                                        constraintSize: Qt.size(thumb.width - 2, thumb.height - 2)
                                        captureSource: thumb.src
                                        live: root.reveal
                                        onHasContentChanged: thumb.has = hasContent
                                        Component.onCompleted: captureFrame()
                                    }
                                }
                                // where it is, when it is not on this desktop
                                RoseFace {
                                    plain: true; bleedPool: true; small: true; still: true; roseRadius: 9; spillA: 0; edgeInk: Theme.swSoft(Theme.swWeave, 0.5)
                                    visible: !cardSlot.modelData.onCur
                                    anchors.left: parent.left
                                    anchors.bottom: parent.bottom
                                    anchors.margins: Theme.s3
                                    height: 18
                                    width: where.implicitWidth + 2 * Theme.s3
                                    radius: 9
                                    color: Theme.soften(Theme.void_, 0.72)
                                    border.width: 1
                                    border.color: Theme.swSoft(Theme.swWeave, 0.5)
                                    Text {
                                        id: where
                                        anchors.centerIn: parent
                                        renderType: Theme.textCrisp
                                        text: cardSlot.modelData.mini ? qsTr("Minimised") : qsTr("Desktop %1").arg(cardSlot.modelData.wsId)
                                        color: Theme.swText
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tMicro
                                    }
                                }
                            }

                            HoverHandler {
                                id: cardHov
                                cursorShape: Qt.PointingHandCursor
                                onHoveredChanged: if (hovered && root.ptrArmed) root.sel = cardSlot.index
                                onPointChanged: if (hovered && root.ptrArmed && root.sel !== cardSlot.index) root.sel = cardSlot.index
                            }
                            TapHandler {
                                id: rfTap1
                                acceptedButtons: Qt.LeftButton
                                onTapped: { root.sel = cardSlot.index; root.commit("click"); }
                            }
                            TapHandler {
                                acceptedButtons: Qt.MiddleButton
                                onTapped: { root.sel = cardSlot.index; root.closeSel(); }
                            }
                        }
                    }
                }
            }

            // footer: the selected window in full, then the keys
            Column {
                id: footer
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.s5
                width: parent.width - 2 * root.pad
                spacing: 2
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: root.cur ? (root.cur.app && root.cur.app !== root.cur.title ? root.cur.app + "  ·  " + root.cur.title : root.cur.title) : ""
                    color: Theme.swText
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption + 2
                    font.weight: Font.DemiBold
                    elide: Text.ElideMiddle
                    maximumLineCount: 1
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    renderType: Theme.textCrisp
                    text: root.sticky
                          ? qsTr("Arrows to move · Enter to switch · Del closes the window · Esc to cancel")
                          : (root.appFilter !== ""
                             ? qsTr("` next window of this app · Shift back · let go of Alt to switch · Esc to cancel")
                             : qsTr("Tab next · Shift+Tab back · let go of Alt to switch · Del closes the window · Esc to cancel"))
                    color: Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }
        }

        }
    }
}
