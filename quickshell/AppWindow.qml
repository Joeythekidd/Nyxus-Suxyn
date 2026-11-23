pragma ComponentBehavior: Bound
// Nyxus Suxyn — THE APP WINDOW. One FloatingWindow chrome for every
// migrated app (Notes, Calculator, Media, Files).
//
// This is the Next Cut template. GTK /opt/nyxus apps do not live here.
// Each app is a QML file in this directory that instantiates AppWindow
// and fills `content`. The live shell owns the instance; `qs ipc` opens it.
//
// ══ WINDOW ═══════════════════════════════════════════════════════════════
// `FloatingWindow`, not PanelWindow: an app you leave open, move, and
// resize — same contract as Settings.qml. Hyprland already floats
// `org.quickshell`. Client-side close because Hyprland draws a border
// and no buttons on a Wayland toplevel.
//
// `color` is transparent so the compositor does not paint a second
// rectangle behind the glass. The FIRST child is an opaque CutRect floor
// (`Theme.surface`) — without it, terminal text reads through the pane
// (owner 2026-08-28, measured in SetSlab.qml: 10.6% transmittance).
// The glass itself is shaders/pane.frag.qsb (the file on disk; there is
// no pane.qsb). Bloom is 0: a floating pane must not spill a 20 px ramp
// onto the desktop (TRK-3651, Pane.qml).
//
// ══ DRAG ════════════════════════════════════════════════════════════════
// Header MouseArea calls startSystemMove(). The close control is outside
// that area so a click on × cannot pick the window up.
//
// ══ 2026-11-21 · APPS STEP 5 — three habits for every app ═══════════════
// 1. A "?" in the header (next to the close button) opens Help at that app's
//    page; F1 does the same. The page comes from `helpSlug`, which defaults
//    from `iconName` (helpSlugFor below), so no app file needed touching.
//    Set `helpSlug: ""` in an app to hide the button.
// 2. Esc closes the window — but only when the app did not use the key
//    itself: the handler sits on the content FocusScope, so it only sees an
//    Esc that nothing inside accepted (a sheet, a preview, a search box).
//    `escCloses: false` opts an app out (Notes: an editor's Esc is not ours).
// 3. The window remembers its size per app in
//    ~/.config/nyxus/winsize-<key>.json (written after a resize settles,
//    read once at start). No polling: one debounced write per resize.
//
// ══ STRINGS ═════════════════════════════════════════════════════════════
// Title, subtitle, and any default-slot text the consumer does not wrap
// must set an explicit width and `elide: Text.ElideRight`. The header
// title already does. Content is clipped.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

FloatingWindow {
    id: win

    // Consumers override. Empty title is still a window people can close.
    property string titleText: qsTr("App")
    property string subtitleText: ""
    property string iconName: ""
    property bool open: false

    // ── apps step 5 ─────────────────────────────────────────────────
    property string helpSlug: win.helpSlugFor(win.iconName)
    property bool escCloses: win.iconName !== "nyxus-notes"
    property string sizeKey: win.iconName.length ? win.iconName : win.titleText
    readonly property bool helpVisible: win.helpSlug.length > 0
    function helpSlugFor(icon) {
        if (!icon || icon === "nyxus-help") return "";
        var m = {
            "nyxus-files": "files-app",
            "nyxus-media": "media-app",
            "nyxus-store": "installing-apps",
            "nyxus-weather": "apps-small",
            "nyxus-viewer": "apps-small",
            "nyxus-archive": "apps-small",
            "nyxus-brain": "brain-app",
            "nyxus-screenshot": "screenshots",
            "nyxus-clock": "clock-alarms",
            "nyxus-calendar": "calendar-app",
            "nyxus-calculator": "calculator-app",
            "nyxus-notes": "notes-app",
            "nyxus-reader": "reader-app",
            "nyxus-cards": "cards-app",
            "nyxus-clipboard": "clipboard-app",
            "computer": "hardware-app",
            "nyxus-sysmon-gtk": "monitor-app"
        };
        return m[icon] || "apps-tour";
    }
    function openHelp() { if (win.helpVisible) Bus.openHelpAt(win.helpSlug); }

    property bool sizeReady: false
    readonly property string sizePath: (Quickshell.env("HOME") || "")
        + "/.config/nyxus/winsize-" + win.sizeKey.replace(/[^A-Za-z0-9_-]/g, "_") + ".json"
    FileView {
        id: sizeFile
        path: win.sizePath
        blockLoading: true
        printErrors: false
        atomicWrites: true
    }
    Timer {
        id: sizeSettle
        interval: 800
        onTriggered: if (win.sizeReady && win.visible && win.width > 0 && win.height > 0)
            sizeFile.setText(JSON.stringify({ w: win.width, h: win.height }))
    }
    Timer {
        id: sizeArm            // ignore the resizes of the window first appearing
        interval: 1500
        onTriggered: win.sizeReady = true
    }
    onWidthChanged: if (win.sizeReady) sizeSettle.restart()
    onHeightChanged: if (win.sizeReady) sizeSettle.restart()
    Component.onCompleted: {
        try {
            const j = JSON.parse(sizeFile.text());
            const w = Math.round(j.w);
            const h = Math.round(j.h);
            if (w >= win.minimumSize.width && h >= win.minimumSize.height
                    && w <= 7680 && h <= 4320) {
                win.implicitWidth = w;
                win.implicitHeight = h;
            }
        } catch (e) { }
    }

    // Rim light. Hover on the chrome raises it (HORIZON §4.4 — light, never
    // a second outline colour).
    property real focusLevel: headerHov.hovered ? 1 : 0

    title: win.titleText
    visible: win.open
    color: "transparent"
    // Quickshell 0.3.1 FloatingWindow has no `flags` property (verified
    // load). Hyprland already floats `org.quickshell` and draws no buttons;
    // the close control below is the client-side chrome.

    implicitWidth: 720
    implicitHeight: 480
    minimumSize: Qt.size(420, 280)

    readonly property int headerH: 48
    readonly property int edge: Theme.s6
    readonly property color ice: Theme.lookPale
    readonly property color iceHair: Theme.lookSeam

    // Safe: the alias target declares no children of its own.
    default property alias content: contentSlot.data

    // Do not assign `open` here — that would break a binding to Bus.
    signal dismissed()
    function dismiss() { win.dismissed() }

    // 2026-11-18: a window closed by the COMPOSITOR (Super+Q / killactive)
    // goes invisible without anyone clearing its Bus.*Open flag, so `open`
    // stayed true and its pollers (Hardware/Sysmon/HardwareCaps) kept
    // spawning helpers behind a window nobody could see. Treat that like the
    // close button. If the consumer cleared `open`, put the visibility
    // binding back so the next open shows the window again.
    onVisibleChanged: {
        if (win.visible) { win.sizeReady = false; sizeArm.restart(); }
        else sizeSettle.stop();
        if (!win.visible && win.open) {
            win.dismissed();
            if (!win.open)
                win.visible = Qt.binding(function () { return win.open; });
        }
    }

    // ── 0 · opaque floor ──────────────────────────────────────────────
    CutRect {
        anchors.fill: parent
        radius: Theme.r3
        color: Theme.surface
    }

    // ── 1 · pane.frag.qsb — the glass ────────────────────────────────
    ShaderEffect {
        id: pane
        anchors.fill: parent
        fragmentShader: Qt.resolvedUrl("shaders/pane.frag.qsb")
        blending: true

        property vector4d geom: Qt.vector4d(width, height, 0, 0)
        property vector4d radii: Qt.vector4d(Theme.r3, Theme.r3, Theme.r3, Theme.r3)
        property vector4d body: Qt.vector4d(Theme.panelMid.r, Theme.panelMid.g,
                                            Theme.panelMid.b, Theme.panelMid.a)
        property vector4d look: Qt.vector4d(Theme.e2Rim, 0.42, 0.55, win.focusLevel)
        property vector4d state: Qt.vector4d(Math.max(0.02, Theme.rimDisp0
            + Theme.rimDispGain * Math.max(0, Math.min(1, win.focusLevel))),
            Theme.lookMagma ? 0.90 : 0, 0, 0)
        property vector4d sweep0: Theme.lookStop(0)
        property vector4d sweep1: Theme.lookStop(1)
        property vector4d sweep2: Theme.lookStop(2)
        property vector4d sweep3: Theme.lookStop(3)
        property vector4d sweep4: Theme.lookStop(4)

        Behavior on look {
            PropertyAnimation {
                duration: Theme.durQuick
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveMove
            }
        }
    }

    // ── 2 · swell (widget stack, same stops as Settings) ─────────────
    CutRect {
        anchors.fill: parent
        radius: Theme.r3
        gradTop: Theme.swellGroundTop
        gradMid: Theme.swellGroundMid
        gradFoot: Theme.swellGroundFoot
    }

    GlassEdge {
        anchors.fill: parent
        radiusTL: Theme.r3; radiusTR: Theme.r3
        radiusBR: Theme.r3; radiusBL: Theme.r3
        body: 0
        wash: 0
        glaze: 1.0
        edging: 1.0
        bleed: 1.0
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.r3
        color: "transparent"
        antialiasing: true
        border.width: 1
        border.color: Theme.soften(win.iceHair, 0.45)
    }

    // ── chrome ───────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 1
        spacing: 0

        Item {
            id: header
            Layout.fillWidth: true
            Layout.preferredHeight: win.headerH
            Layout.maximumHeight: win.headerH
            clip: true

            HoverHandler { id: headerHov }

            MouseArea {
                id: drag
                anchors.fill: parent
                anchors.rightMargin: win.helpVisible ? 68 : 36
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.SizeAllCursor
                onPressed: win.startSystemMove()
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: win.edge
                anchors.rightMargin: Theme.s4
                spacing: Theme.s4

                CrystalGem {
                    visible: win.iconName.length > 0
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    Layout.alignment: Qt.AlignVCenter
                    iconName: win.iconName
                    hot: headerHov.hovered
                    on: win.open
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.maximumWidth: header.width - 36 - (win.helpVisible ? 32 : 0) - win.edge - Theme.s4
                                       - (win.iconName.length > 0 ? 28 + Theme.s4 : 0)
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    Text {
                        Layout.fillWidth: true
                        text: win.titleText
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tHead
                        font.weight: Font.DemiBold
                        font.hintingPreference: Theme.textHint
                        renderType: Theme.textRender
                        elide: Text.ElideRight
                        clip: true
                        maximumLineCount: 1
                        wrapMode: Text.NoWrap
                    }

                    Text {
                        visible: win.subtitleText.length > 0
                        Layout.fillWidth: true
                        text: win.subtitleText
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.hintingPreference: Theme.textHint
                        renderType: Theme.textRender
                        elide: Text.ElideRight
                        clip: true
                        maximumLineCount: 1
                        wrapMode: Text.NoWrap
                    }
                }

                Rectangle {
                    visible: win.helpVisible
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    Layout.alignment: Qt.AlignVCenter
                    radius: Theme.r1
                    scale: helpTap.pressed ? 0.94 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuint } }
                    color: helpHov.hovered ? Theme.soften(win.ice, 0.30) : "transparent"
                    border.width: 1
                    border.color: Theme.soften(win.iceHair, helpHov.hovered ? 0.85 : 0.40)
                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }

                    Text {
                        anchors.centerIn: parent
                        text: "?"
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Font.DemiBold
                        color: helpHov.hovered ? Theme.text : Theme.textMuted
                    }

                    HoverHandler { id: helpHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: helpTap; onTapped: win.openHelp() }
                }

                Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    Layout.alignment: Qt.AlignVCenter
                    radius: Theme.r1
                    scale: closeTap.pressed ? 0.94 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuint } }
                    color: closeHov.hovered ? Theme.soften(Theme.danger, 0.30)
                                            : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }

                    Text {
                        anchors.centerIn: parent
                        text: "\uf00d"
                        font.family: Theme.fIcon
                        font.pixelSize: Theme.tBody
                        color: closeHov.hovered ? Theme.text : Theme.textMuted
                    }

                    HoverHandler { id: closeHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: closeTap; onTapped: win.dismiss() }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: Theme.soften(win.iceHair, 0.45)
            }
        }

        // A FocusScope so the window's keys land inside the app, and Esc / F1
        // that no app item accepted bubble up to the handlers here.
        FocusScope {
            id: contentSlot
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: win.edge
            clip: true
            focus: true
            Keys.onEscapePressed: function (ev) {
                if (win.escCloses) { win.dismiss(); ev.accepted = true; }
                else ev.accepted = false;
            }
            Keys.onPressed: function (ev) {
                if (ev.key === Qt.Key_F1 && win.helpVisible) {
                    win.openHelp();
                    ev.accepted = true;
                }
            }
        }
    }
}
