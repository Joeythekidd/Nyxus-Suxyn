pragma ComponentBehavior: Bound
// Nyxus Suxyn — the GUIDED TOUR (tour-1202, audit: no guided tour).
//
// A full-screen overlay that dims the desktop and points at the REAL things, one at a time: the Start
// button, Start's search, the flyout, the widgets column, Task View, Settings. Each stop is a card with
// a short sentence and Back / Next / End; Esc ends it. Left / Right / Enter / Space step.
//
// WHERE THINGS ARE: nothing is a hard-coded pixel. The Start button sits where the bar says
// (BarGeo.sigilX, Theme.barHeight), the widgets column where the column published itself
// (BarGeo.colScreen / colW / colRight / colBottom), and the Start card and the flyout from the same
// Theme tokens their own windows are sized with (hStart, wFlyout, chromeH, s8 ...). A column with no
// cards on it is skipped, the tour never points at an empty place.
//
// For the stops that are surfaces (Start, the flyout, Task View, Settings) the tour OPENS the real
// surface behind the dim so you see it as it is, and puts it away again on the way out.
//
// Opened from Help (Take the tour), the welcome's last step, Settings > About, and
// `qs ipc call tour open` (not `show`: the command line takes that word for itself, see the handler).
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: root

    readonly property bool shown: Bus.tourOpen
    visible: root.shown || cardFade.running
    property int at: 0

    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-tour"
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region { width: root.shown ? root.width : 0; height: root.shown ? root.height : 0 }

    readonly property real sw: root.width
    readonly property real sh: root.height

    // ── where each real thing is (screen coordinates; this window covers the screen) ──
    readonly property var geo: ({
        start:   Qt.rect(BarGeo.sigilX - Theme.s4, root.sh - 16 - Theme.barHeight - Theme.s3, 148, Theme.barHeight + Theme.s5),
        // Start's own card: left s7, standing barGap above the bar, 560 + 2*s8 wide, hStart tall (clamped to the screen)
        card:    Qt.rect(Theme.s7, root.sh - Theme.chromeH - Theme.s5 - Math.min(Theme.hStart, root.sh - Theme.chromeH - Theme.s5 - 16),
                         Math.min(560 + 2 * Theme.s8, root.sw - 16), Math.min(Theme.hStart, root.sh - Theme.chromeH - Theme.s5 - 16)),
        flyout:  Qt.rect(root.sw - Theme.wFlyout - Theme.s8, Theme.s8, Theme.wFlyout,
                         Math.max(320, root.sh - Theme.chromeH - 2 * Theme.s8)),
        widgets: Qt.rect(root.sw - BarGeo.colRight - BarGeo.colW, Theme.s8, BarGeo.colW,
                         Math.max(0, root.sh - BarGeo.colBottom - Theme.s8)),
        bar:     Qt.rect(0, root.sh - Theme.chromeH, root.sw, Theme.chromeH),
        desk:    Qt.rect(0, 0, root.sw, root.sh - Theme.chromeH)
    })
    // the Start card's search line is the top of the card
    // Start's header (greeting + date) is 140 px tall, then the search line, 52 px
    readonly property rect searchRect: Qt.rect(root.geo.card.x + Theme.s6, root.geo.card.y + 142, root.geo.card.width - 2 * Theme.s6, 52)

    readonly property var stops: {
        var s = [
            { key: "start", title: qsTr("This is Start"),
              body: qsTr("Click the mark, or press Super + Space. Everything begins here: your apps, files, settings, and the power menu."),
              hole: root.geo.start, keyHint: ["Super", "Space"] },
            { key: "search", title: qsTr("Start is also search"),
              body: qsTr("Open Start and just type. It finds apps, files and settings, does quick sums, and Enter opens the first match."),
              hole: root.searchRect, keyHint: ["Super", "Space"], surface: "launcher" },
            { key: "flyout", title: qsTr("The flyout"),
              body: qsTr("Quick settings and your notifications live at the right edge: Wi-Fi, volume, brightness, night light and more. Push the pointer to the edge, or click the clock or the gauges on the bar."),
              hole: root.geo.flyout, keyHint: [], surface: "flyout" }
        ];
        if (BarGeo.colOn && root.geo.widgets.height > 60)
            s.push({ key: "widgets", title: qsTr("Your widgets"),
                     body: qsTr("A calendar, the weather, notes and more, live on the desktop. Drag them, right-click to change them, add more in Settings, Widgets."),
                     hole: root.geo.widgets, keyHint: [] });
        s.push({ key: "taskview", title: qsTr("Task View and desktops"),
                 body: qsTr("Every open window at a glance, and your desktops (workspaces) to spread work across. Super+Tab opens it; Alt+Tab flips between windows."),
                 hole: root.geo.desk, keyHint: ["Super", "Tab"], surface: "taskview", cardAt: "center" });
        s.push({ key: "settings", title: qsTr("Settings"),
                 body: qsTr("Wi-Fi, sound, look, accounts, privacy, updates: all here. It has its own search, and Help is one click away in the Start menu."),
                 hole: null, surface: "settings", cardAt: "right" });
        s.push({ key: "end", title: qsTr("That's the tour"),
                 body: qsTr("Open Help any time for the whole book, and take this tour again from its front page. Enjoy the place."),
                 hole: null, cardAt: "center" });
        return s;
    }
    readonly property int count: root.stops.length
    readonly property var cur: root.stops[Math.max(0, Math.min(root.count - 1, root.at))]
    readonly property rect hole: root.cur.hole ? root.cur.hole : Qt.rect(0, 0, 0, 0)
    readonly property bool hasHole: !!root.cur.hole

    // ── driving the real surfaces ────────────────────────────────────────
    property bool _openedSettings: false
    function _put(surface) {
        // what this stop needs on screen; everything else of ours is put away first
        Bus.launcherOpen = surface === "launcher";
        Bus.flyoutOpen = surface === "flyout";
        Bus.taskViewOpen = surface === "taskview";
        if (surface === "settings") { if (!Bus.settingsOpen) { root._openedSettings = true; Bus.openSettings(""); } }
        else if (root._openedSettings) { Bus.settingsOpen = false; root._openedSettings = false; }
    }
    function go(i) {
        root.at = Math.max(0, Math.min(root.count - 1, i));
        root._put(root.cur.surface || "");
    }
    function next() { if (root.at < root.count - 1) root.go(root.at + 1); else root.end(); }
    function back() { root.go(root.at - 1); }
    function end() {
        root._put("");
        Bus.closeTour();
    }
    onShownChanged: if (root.shown) { root.at = 0; root._put(""); Qt.callLater(function () { keys.forceActiveFocus(); }); }

    // ── the dim, with a real hole in it ──────────────────────────────────
    readonly property color dim: Theme.soften(Theme.void_, 0.70)
    Item {
        id: stage
        anchors.fill: parent
        opacity: root.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { id: cardFade; duration: Theme.openMs(root.shown); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(root.shown) } }

        // no hole: one flat dim
        Rectangle { anchors.fill: parent; color: root.dim; visible: !root.hasHole }
        // a hole: four slabs around it
        Item {
            anchors.fill: parent
            visible: root.hasHole
            readonly property real hx: Math.max(0, root.hole.x - Theme.s3)
            readonly property real hy: Math.max(0, root.hole.y - Theme.s3)
            readonly property real hr: Math.min(root.sw, root.hole.x + root.hole.width + Theme.s3)
            readonly property real hb: Math.min(root.sh, root.hole.y + root.hole.height + Theme.s3)
            Rectangle { x: 0; y: 0; width: root.sw; height: parent.hy; color: root.dim }
            Rectangle { x: 0; y: parent.hb; width: root.sw; height: root.sh - parent.hb; color: root.dim }
            Rectangle { x: 0; y: parent.hy; width: parent.hx; height: parent.hb - parent.hy; color: root.dim }
            Rectangle { x: parent.hr; y: parent.hy; width: root.sw - parent.hr; height: parent.hb - parent.hy; color: root.dim }
            // the copper ring round the real thing
            Rectangle {
                id: ring
                x: parent.hx; y: parent.hy; width: parent.hr - parent.hx; height: parent.hb - parent.hy
                radius: Theme.r2
                color: "transparent"
                border.width: 2
                border.color: Theme.swSoft(Theme.swWeave, 0.95)
                Behavior on x { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                Rectangle {
                    anchors.fill: parent; anchors.margins: -5; radius: parent.radius + 5
                    color: "transparent"; border.width: 1; border.color: Theme.swSoft(Theme.swWeave, 0.35)
                    SequentialAnimation on opacity {
                        running: root.shown && !Theme.stillMotion; loops: Animation.Infinite
                        NumberAnimation { from: 1; to: 0.15; duration: 1100; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 0.15; to: 1; duration: 1100; easing.type: Easing.InOutSine }
                    }
                }
            }
        }
        // the dim swallows every click: the tour is driven by its own buttons and keys
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: false; onWheel: function (w) { w.accepted = true; }
                    z: -1 }
    }

    FocusScope {
        id: keys
        anchors.fill: parent
        focus: root.shown
        Keys.onEscapePressed: root.end()
        Keys.onLeftPressed: root.back()
        Keys.onRightPressed: root.next()
        Keys.onReturnPressed: root.next()
        Keys.onEnterPressed: root.next()
        Keys.onSpacePressed: root.next()

        Rectangle {
            id: card
            width: 400
            height: cardCol.implicitHeight + Theme.s8 * 2
            radius: Theme.r2
            color: "transparent"
            opacity: root.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.openMs(root.shown); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(root.shown) } }

            // where the card goes: beside the hole (right, then left, then above, then below),
            // inside the screen; the whole-screen stops put it where their own data says.
            readonly property real gap: Theme.s7
            readonly property var place: {
                var h = root.hole, w = card.width, ch = card.height, W = root.sw, H = root.sh;
                var hx = h.x - Theme.s3, hy = h.y - Theme.s3, hw = h.width + 2 * Theme.s3, hh = h.height + 2 * Theme.s3;
                var m = Theme.s8, bar = Theme.chromeH + m;
                function clamp(x, y) { return Qt.point(Math.max(m, Math.min(W - w - m, x)), Math.max(m, Math.min(H - bar - ch + Theme.s8, y))); }
                var at = root.cur.cardAt;
                if (at === "right")
                    return Qt.point(W - w - Theme.s8, Math.max(m, (H - bar - ch) / 2));
                if (!root.hasHole || at === "center")
                    return Qt.point((W - w) / 2, Math.max(m, H - bar - ch - Theme.s9));
                if (hx + hw + card.gap + w <= W - m)  return clamp(hx + hw + card.gap, hy + hh / 2 - ch / 2);
                if (hx - card.gap - w >= m)           return clamp(hx - card.gap - w, hy + hh / 2 - ch / 2);
                if (hy - card.gap - ch >= m)          return clamp(hx + hw / 2 - w / 2, hy - card.gap - ch);
                return clamp(hx + hw / 2 - w / 2, hy + hh + card.gap);
            }
            x: place.x
            y: place.y
            Behavior on x { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }

            // THE GLASS · one recipe: StartSlab { cornerRadius: Theme.r2; seam: true }, the same slab AppWindow stands on
            StartSlab {
                anchors.fill: parent
                cornerRadius: Theme.r2
                seam: true
                floorOn: true      // floats over a dimmed screen with windows behind: opaque floor like AppWindow
            }

            ColumnLayout {
                id: cardCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s8 }
                spacing: Theme.s4
                // the stop's drawn picture (EmptyArt.js, the t- pictures: the same hand as every empty state)
                EmptyArt { id: tourPicture; visible: has; name: "t-" + root.cur.key; size: 144 }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("TOUR · %1 OF %2").arg(root.at + 1).arg(root.count)
                    color: Theme.swWeave; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.letterSpacing: 1.6
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: root.cur.title
                    color: Theme.swText; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp; lineHeight: 1.25
                    textFormat: Text.PlainText
                    text: root.cur.body
                    color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
                Row {
                    visible: !!root.cur.keyHint && root.cur.keyHint.length > 0
                    spacing: Theme.s3
                    Repeater {
                        model: root.cur.keyHint || []
                        delegate: RoseFace {
                            id: kc
                            required property string modelData
                            plain: true; small: true; still: true; spillA: 0; edgeInk: Theme.swSoft(Theme.swWeave, 0.7)
                            height: 26; width: Math.max(30, kt.implicitWidth + Theme.s6); radius: Theme.r1
                            color: Theme.swSoft(Theme.washInk, 0.06)
                            border.width: 1; border.color: Theme.swSoft(Theme.swWeave, 0.7)
                            Text { id: kt; anchors.centerIn: parent; renderType: Theme.textCrisp; text: kc.modelData
                                   color: Theme.swText; font.family: Theme.fNum; font.pixelSize: Theme.tLabel }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s3
                    spacing: Theme.s4
                    SetButton { text: qsTr("End tour"); ghost: true; small: true; tip: qsTr("Esc"); onClicked: root.end() }
                    Item { Layout.fillWidth: true }
                    Row {
                        spacing: Theme.s2
                        Repeater {
                            model: root.count
                            Rectangle {
                                id: pd
                                required property int index
                                width: pd.index === root.at ? 16 : 6; height: 6; radius: 3
                                color: pd.index === root.at ? Theme.swWeave : Theme.soften(Theme.swLabel, 0.4)
                                Behavior on width { NumberAnimation { duration: Theme.durQuick } }
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    SetButton { text: qsTr("Back"); icon: "prev"; small: true; enabled: root.at > 0; opacity: root.at > 0 ? 1 : 0.35; onClicked: root.back() }
                    SetButton { text: root.at === root.count - 1 ? qsTr("Done") : qsTr("Next"); primary: true; small: true; onClicked: root.next() }
                }
            }
        }
    }

    IpcHandler {
        target: "tour"
        function ready(): string { return "ready"; }
        // `open` is the door. `qs ipc call tour show` never arrives: `show` is also a sub-command of
        // `qs ipc`, which then prints this list and exits 0 (measured in Screensaver.qml, 2026-08-17).
        function open(): string { return show(); }
        function show(): string { Bus.openTour(); return "tour"; }
        function hide(): string { root.end(); return "hidden"; }
        function go(i: string): string { root.go(parseInt(i)); return "stop " + root.at + " " + root.cur.key; }
        function state(): string {
            return JSON.stringify({ open: Bus.tourOpen, at: root.at, key: root.cur.key, count: root.count,
                                    hole: root.hasHole ? [Math.round(root.hole.x), Math.round(root.hole.y), Math.round(root.hole.width), Math.round(root.hole.height)] : null,
                                    card: [Math.round(card.x), Math.round(card.y), Math.round(card.width), Math.round(card.height)] });
        }
    }
}
