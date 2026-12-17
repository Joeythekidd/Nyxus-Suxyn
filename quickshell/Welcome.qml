pragma ComponentBehavior: Bound
// Nyxus Suxyn — the FIRST-RUN WELCOME (tour-1202, audit: no first-run experience).
//
// A full-screen overlay in the shell (no separate GTK program): hello, your picture and name, Wi-Fi,
// a wallpaper, three privacy choices, the keys worth knowing, done. Back / Next / Skip, progress dots,
// Left / Right / Enter / Esc, every control reachable with Tab.
//
// WHEN IT SHOWS
//   · by itself, ONCE, on an account the installer provisioned: the skeleton ships
//     ~/.local/state/nyxus/firstrun.json = {"done": false}. No file = no welcome, so an account that
//     already exists (it never had that file) is never greeted by it. Finishing or skipping writes
//     {"done": true, ...} and it never shows again.
//   · on request, any time: Settings > About "Run the welcome again", `qs ipc call welcome show`.
//
// Everything it changes is the real thing, through the same doors Settings uses: ~/.face (account
// picture), Sys.wifiTap / wifiJoin (the flyout's rule), nyxus-set-wallpaper + sky_mode, SettingsStore.
// Nothing here is a copy of a setting; every choice can be changed later in Settings.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

PanelWindow {
    id: root

    // ── state ────────────────────────────────────────────────────────────
    readonly property bool shown: Bus.welcomeOpen
    visible: root.shown || fade.running
    property int step: 0
    readonly property var steps: [
        { key: "manifesto", title: qsTr("Before anything else"), eyebrow: qsTr("MANIFESTO") },
        { key: "hello",     title: qsTr("Welcome"),             eyebrow: qsTr("HELLO") },
        { key: "you",       title: qsTr("Make it yours"),      eyebrow: qsTr("YOU") },
        { key: "wifi",      title: qsTr("Get online"),         eyebrow: qsTr("WI-FI") },
        { key: "wallpaper", title: qsTr("Pick a wallpaper"),   eyebrow: qsTr("LOOK") },
        { key: "privacy",   title: qsTr("Your privacy"),       eyebrow: qsTr("PRIVACY") },
        { key: "keys",      title: qsTr("Keys worth knowing"), eyebrow: qsTr("SHORTCUTS") },
        { key: "done",      title: qsTr("You're all set"),     eyebrow: qsTr("DONE") }
    ]
    readonly property int last: root.steps.length - 1
    readonly property string stepKey: root.steps[Math.max(0, Math.min(root.last, root.step))].key
    readonly property string flagPath: Sys.homeDir + "/.local/state/nyxus/firstrun.json"
    readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME") || "user"
    readonly property bool _editing: String(root.activeFocusItem).indexOf("TextInput") === 0              // a text field has the keyboard: arrows belong to it

    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-welcome"
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region { width: root.shown ? root.width : 0; height: root.shown ? root.height : 0 }

    function go(i) { root.step = Math.max(0, Math.min(root.last, i)); }
    function next() { if (root.step < root.last) root.go(root.step + 1); else root.finish("finished"); }
    function back() { root.go(root.step - 1); }
    function finish(how) {
        root.writeFlag(how);
        Bus.closeWelcome();
    }
    function writeFlag(how) {
        flagWrite.command = ["sh", "-c",
            '[ -e /run/archiso ] && exit 0; '   // live ISO session: never write first-run state into a throw-away home
          + 'mkdir -p "$HOME/.local/state/nyxus" && printf \'{"done": true, "how": "%s", "at": "%s"}\\n\' "$1" "$(date -Iseconds)" > "$HOME/.local/state/nyxus/firstrun.json"',
            "sh", how];
        flagWrite.running = true;
    }
    Process { id: flagWrite }

    // a fresh run always starts at the beginning
    onShownChanged: if (root.shown) { root.step = 0; Qt.callLater(function () { keys.forceActiveFocus(); }); }

    // ── the once-only check, at shell start ─────────────────────────────
    // Reads the flag; only an explicit {"done": false} (the installer's file) opens the welcome.
    // Never in the live ISO session (/run/archiso): the live user's home is thrown away, the screen carries the
    // Install button, and the installed account gets its own first run. "Run the welcome again" still works.
    Process {
        id: flagRead
        running: true
        command: ["sh", "-c", '[ -e /run/archiso ] && exit 0; cat "$HOME/.local/state/nyxus/firstrun.json" 2>/dev/null || true']   // /run/archiso = the live ISO session: no auto-welcome over the Install desktop
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                if (t === "") return;                       // no file: an existing account, never auto-shown
                try {
                    var j = JSON.parse(t);
                    if (j && j.done === false) autoShow.start();
                } catch (e) { }
            }
        }
    }
    Timer { id: autoShow; interval: 2500; onTriggered: Bus.openWelcome() }

    // ── pictures / wallpapers / name: the probes ────────────────────────
    property var pictures: []
    Process {
        id: pictureProbe
        command: ["sh", "-c",
            'd="$HOME/Pictures"; [ -d "$d" ] || exit 0; '
          + 'find "$d" -maxdepth 2 -type f \\( -iname "*.png" -o -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.webp" \\) '
          + '-size -10M -not -path "*/Screenshots*" -printf "%T@\\t%p\\n" | sort -rn | head -n 6 | cut -f2-']
        stdout: StdioCollector {
            onStreamFinished: root.pictures = String(this.text).split("\n").filter(function (x) { return x !== ""; })
        }
    }
    property string faceNote: ""
    property int faceRev: 0
    Process {
        id: faceSet
        property string src: ""
        command: ["sh", "-c", 'cp -- "$1" "$HOME/.face.nyxus-new" && mv -f -T -- "$HOME/.face.nyxus-new" "$HOME/.face"', "sh", faceSet.src]
        onExited: function (code) {
            root.faceNote = code === 0 ? qsTr("Picture set. Start and the flyout use it now.") : qsTr("Could not set that picture.");
            Sys.refreshFace();
            root.faceRev++;
        }
    }
    function setFace(p) {
        if (faceSet.running || !/\.(png|jpe?g|webp)$/i.test(String(p))) return;
        faceSet.src = String(p);
        faceSet.running = true;
    }
    Process {
        id: facePick
        command: ["zenity", "--file-selection", "--title=" + qsTr("Choose an account picture"),
                  "--file-filter=" + qsTr("Images") + " | *.png *.jpg *.jpeg *.webp *.PNG *.JPG *.JPEG *.WEBP"]
        stdout: StdioCollector { onStreamFinished: { var p = String(this.text).trim(); if (p !== "") root.setFace(p); } }
    }

    readonly property string ctlPre: 'PATH="$HOME/.local/bin:/usr/local/bin:$PATH"; '
    property var walls: []
    property bool _sorted: false
    // the picture in use comes first, once per visit (never reshuffled under the pointer)
    function sortWalls() {
        if (root._sorted || root.wallCurrent === "" || root.walls.length === 0) return;
        var cur = root.wallCurrent, a = root.walls.slice();
        a.sort(function (x, y) { return (y.path === cur) - (x.path === cur); });
        root._sorted = true;
        root.walls = a;
    }
    property string wallCurrent: ""
    Process {
        id: wallList
        command: ["sh", "-c", root.ctlPre + "nyxus-wallpaper-ctl list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [], lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var f = lines[i].split("\t");
                    if (f.length < 3 || f[0] === "") continue;
                    out.push({ slug: f[0], path: f[1], source: f[2], layeredBase: f.length > 3 ? f[3] : "" });
                }
                root.walls = out;
                root.sortWalls();
            }
        }
    }
    Process {
        id: wallCur
        command: ["sh", "-c", root.ctlPre + "nyxus-wallpaper-ctl current"]
        stdout: StdioCollector {
            onStreamFinished: { var l = String(this.text).replace(/\n$/, "").split("\t"); root.wallCurrent = l.length > 1 ? l[1] : ""; root.sortWalls(); }
        }
    }
    Process {
        id: wallApply
        property string path: ""
        command: ["sh", "-c", root.ctlPre + '[ -r "$1" ] && exec nyxus-set-wallpaper "$1"', "sh", wallApply.path]
        onExited: wallCur.running = true
    }
    function applyWall(w) {
        if (wallApply.running) return;
        if (w.layeredBase) SettingsStore.setValues({ sky_mode: "layered", layered_wall_base: w.layeredBase });
        else SettingsStore.setValue("sky_mode", "wallpaper");
        SettingsStore.flush();
        root.wallCurrent = w.path;
        wallApply.path = w.path;
        wallApply.running = true;
    }
    Process { id: rescan; command: ["nmcli", "device", "wifi", "rescan"] }

    // each step loads what it needs when it comes up
    onStepKeyChanged: {
        if (root.stepKey === "you" && !pictureProbe.running) pictureProbe.running = true;
        if (root.stepKey === "wallpaper") { root._sorted = false; wallList.running = true; wallCur.running = true; }
        if (root.stepKey === "wifi" && Sys.hasWifi) rescan.running = true;
    }

    // ── the look ─────────────────────────────────────────────────────────
    Rectangle {
        id: scrim
        anchors.fill: parent
        color: Theme.soften(Theme.void_, 0.80)
        opacity: root.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { id: fade; duration: Theme.openMs(root.shown); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(root.shown) } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = true; } }
    }

    FocusScope {
        id: keys
        anchors.fill: parent
        focus: root.shown
        Keys.onEscapePressed: root.finish("skipped")
        Keys.onLeftPressed: function (e) { if (!root._editing) root.back(); else e.accepted = false; }
        Keys.onRightPressed: function (e) { if (!root._editing) root.next(); else e.accepted = false; }
        Keys.onReturnPressed: root.next()
        Keys.onEnterPressed: root.next()
        // the manifesto page scrolls: Up / Down / PageUp / PageDown / Home / End move it
        Keys.onUpPressed: function (e) { if (root.stepKey === "manifesto" && body.item) body.item.scrollBy(-90); else e.accepted = false; }
        Keys.onDownPressed: function (e) { if (root.stepKey === "manifesto" && body.item) body.item.scrollBy(90); else e.accepted = false; }
        Keys.onPressed: function (e) {
            if (root.stepKey !== "manifesto" || !body.item) return;
            if (e.key === Qt.Key_PageDown) { body.item.scrollBy(body.height * 0.85); e.accepted = true; }
            else if (e.key === Qt.Key_PageUp) { body.item.scrollBy(-body.height * 0.85); e.accepted = true; }
            else if (e.key === Qt.Key_Home) { body.item.scrollBy(-1e6); e.accepted = true; }
            else if (e.key === Qt.Key_End) { body.item.scrollBy(1e6); e.accepted = true; }
        }

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: Math.min(880, parent.width - Theme.s10 * 2)
            height: Math.min(600, parent.height - Theme.s10 * 2)
            radius: Theme.r2
            color: "transparent"
            opacity: root.shown ? 1 : 0
            scale: root.shown ? 1 : 0.97
            Behavior on opacity { NumberAnimation { duration: Theme.openMs(root.shown); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(root.shown) } }
            Behavior on scale { NumberAnimation { duration: Theme.openMs(root.shown); easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.openCurve(root.shown) } }

            // THE GLASS · one recipe: StartSlab { cornerRadius: Theme.r2; seam: true }, the same slab AppWindow stands on
            StartSlab {
                anchors.fill: parent
                cornerRadius: Theme.r2
                seam: true
                floorOn: true      // floats over a dimmed screen with windows behind: opaque floor like AppWindow
            }

            ColumnLayout {
                anchors { fill: parent; margins: Theme.s9 }
                spacing: Theme.s6

                // header: step eyebrow + title, and the step's drawn picture beside them (EmptyArt.js, the w- pictures:
                // the same hand as every empty state). Beside the title, not above it, so no step loses height to it.
                // The manifesto has none: its wordmark is its picture.
                RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s6
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s2
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("%1 · STEP %2 OF %3").arg(root.steps[root.step].eyebrow).arg(root.step + 1).arg(root.steps.length)
                        color: Theme.swWeave
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                        font.letterSpacing: 1.6
                    }
                    Text {
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: root.steps[root.step].title
                        color: Theme.swText
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        elide: Text.ElideRight
                    }
                }
                EmptyArt {
                    id: welcomePicture
                    visible: has && root.stepKey !== "manifesto" && !(Theme.mxBleed && root.stepKey === "hello")     // hello shows its picture large, in the body
                    Layout.alignment: Qt.AlignVCenter
                    name: "w-" + root.stepKey
                    size: 144
                }
                }

                // body
                Loader {
                    id: body
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    sourceComponent: root.stepKey === "manifesto" ? cManifesto
                                   : root.stepKey === "hello" ? cHello
                                   : root.stepKey === "you" ? cYou
                                   : root.stepKey === "wifi" ? cWifi
                                   : root.stepKey === "wallpaper" ? cWall
                                   : root.stepKey === "privacy" ? cPrivacy
                                   : root.stepKey === "keys" ? cKeys : cDone
                }

                // footer: Skip · dots · Back / Next
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    SetButton {
                        text: qsTr("Skip")
                        ghost: true
                        tip: qsTr("Close the welcome · Esc")
                        onClicked: root.finish("skipped")
                    }
                    Item { Layout.fillWidth: true }
                    Row {
                        spacing: Theme.s4
                        Repeater {
                            model: root.steps.length
                            Item {
                                id: dot
                                required property int index
                                width: 18; height: 18
                                readonly property bool cur: dot.index === root.step
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: dot.cur ? 18 : 8; height: 8; radius: 4
                                    color: dot.cur ? Theme.swWeave : (dot.index < root.step ? Theme.soften(Theme.accFill, 0.75) : Theme.soften(Theme.swLabel, 0.35))
                                    Behavior on width { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.go(dot.index) }
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    SetButton {
                        text: qsTr("Back")
                        icon: "prev"
                        enabled: root.step > 0
                        opacity: root.step > 0 ? 1 : 0.35
                        onClicked: root.back()
                    }
                    SetButton {
                        text: root.step === root.last ? qsTr("Start using Nyxus") : qsTr("Next")
                        primary: true
                        onClicked: root.next()
                    }
                }
            }
        }
    }

    // ═══════════════════ the pages ═══════════════════
    // Michroma is the boot / login wordmark face (OFL, shipped in fonts/). If it cannot load the
    // title face stands in, so the page never shows a missing-font box.
    FontLoader { id: michroma; source: Qt.resolvedUrl("fonts/Michroma-Regular.ttf") }
    readonly property string wordmarkFont: michroma.status === FontLoader.Ready ? michroma.name : Theme.fUiTitle

    Component {
        id: cManifesto
        Item {
            id: mp
            function scrollBy(d) { mf.contentY = Math.max(0, Math.min(Math.max(0, mf.contentHeight - mf.height), mf.contentY + d)); }
            Flickable {
                id: mf
                anchors.fill: parent
                contentWidth: width
                contentHeight: mcol.implicitHeight + Theme.s6
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                // the words run past the page: they fade out where there is more to read (below, and above once it
                // has been scrolled) instead of being cut by the card's edge; the rail on the right shows how far
                layer.enabled: mf.contentHeight > mf.height + 1
                layer.effect: MultiEffect { maskEnabled: true; maskSource: mfMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                Behavior on contentY { enabled: !mf.moving && !mf.dragging; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                ColumnLayout {
                    id: mcol
                    width: Math.min(560, mf.width - Theme.s9)
                    x: Math.round((mf.width - width) / 2)
                    spacing: Theme.s6
                    Text {
                        Layout.fillWidth: true; Layout.topMargin: Theme.s2
                        renderType: Theme.textCrisp
                        text: "WELCOME TO"
                        color: Theme.swWeave
                        font.family: root.wordmarkFont; font.pixelSize: Theme.tLabel; font.letterSpacing: 5
                    }
                    Text {
                        Layout.fillWidth: true; Layout.topMargin: -Theme.s4
                        renderType: Theme.textCrisp
                        text: "NYXUS."
                        color: Theme.swText
                        font.family: root.wordmarkFont; font.pixelSize: Math.round(Theme.tDisplay * 1.5); font.letterSpacing: 7
                    }
                    Rectangle { Layout.preferredWidth: 56; Layout.preferredHeight: 1; color: Theme.swSoft(Theme.swWeave, 0.8) }
                    Repeater {
                        model: Bus.manifestoParas
                        Text {
                            required property string modelData
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap; renderType: Theme.textCrisp; lineHeight: 1.6
                            text: modelData
                            color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tBody + 2
                        }
                    }
                    Text {
                        Layout.fillWidth: true; Layout.topMargin: Theme.s3; Layout.bottomMargin: Theme.s4
                        wrapMode: Text.WordWrap; renderType: Theme.textCrisp; lineHeight: 1.6
                        text: Bus.manifestoSign.toUpperCase()
                        color: Theme.swAccInk
                        font.family: root.wordmarkFont; font.pixelSize: Theme.tCaption + 1; font.letterSpacing: 2.6
                    }
                }
            }
            Item {
                id: mfMask
                anchors.fill: mf
                visible: false
                layer.enabled: true
                readonly property real edge: Math.min(0.2, 56 / Math.max(1, height))
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0; color: mf.atYBeginning ? Theme.mbW : "transparent" }
                        GradientStop { position: mfMask.edge; color: Theme.mbW }
                        GradientStop { position: 1 - mfMask.edge; color: Theme.mbW }
                        GradientStop { position: 1; color: mf.atYEnd ? Theme.mbW : "transparent" }
                    }
                }
            }
            ScrollRail { flick: mf; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
        }
    }

    Component {
        id: cHello
        Item {
            RowLayout {
                anchors.centerIn: parent
                width: parent.width
                spacing: Theme.s9
                // black from the glass: white is the only light, so the step's own drawn picture stands here, large, in place of
                // the old mark and its warm halo (the mark is kept for the other look)
                SigilMark { visible: !Theme.mxBleed; Layout.preferredWidth: 150; Layout.preferredHeight: 150; Layout.alignment: Qt.AlignVCenter }
                EmptyArt { visible: Theme.mxBleed && has; name: "w-hello"; size: 232; Layout.alignment: Qt.AlignVCenter }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                        text: qsTr("Hello, and welcome to Nyxus.")
                        color: Theme.swText; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle
                    }
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp; lineHeight: 1.25
                        text: qsTr("A minute of choices and this computer is yours: your picture, the network, a wallpaper, what you share, and the few keys that make everything quick.")
                        color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                    }
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp; lineHeight: 1.25
                        text: qsTr("Nothing here is permanent. Every choice lives in Settings, and you can open this welcome again from Settings, About.")
                        color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                }
            }
        }
    }

    Component {
        id: cYou
        Item {
            RowLayout {
                anchors.fill: parent
                spacing: Theme.s9
                ColumnLayout {
                    Layout.preferredWidth: 200
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.s5
                    SetAvatar {
                        id: av
                        Layout.alignment: Qt.AlignHCenter
                        size: 128
                        source: Sys.hasFace ? (Sys.facePath + "?r=" + root.faceRev) : ""
                        initials: (nameField.text !== "" ? nameField.text : root.userName).slice(0, 1).toUpperCase() || "?"
                    }
                    SetButton {
                        Layout.alignment: Qt.AlignHCenter
                        text: qsTr("Choose a picture…")
                        icon: "img"
                        busy: facePick.running || faceSet.running
                        onClicked: facePick.running = true
                    }
                    Text {
                        Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                        renderType: Theme.textCrisp
                        visible: root.faceNote !== ""
                        text: root.faceNote; color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.s5
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("WHAT SHOULD WE CALL YOU?"); color: Theme.swLabel
                        font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.letterSpacing: 1.4
                    }
                    SetField {
                        id: nameField
                        Layout.fillWidth: true
                        placeholder: qsTr("Your name")
                        maximumLength: 40
                        text: SettingsStore.stringValue("account_display_name", "")
                        onTextChanged: SettingsStore.setValue("account_display_name", nameField.text.trim())
                    }
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: qsTr("Used in greetings. The login name stays %1.").arg(root.userName)
                        color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                    Text {
                        renderType: Theme.textCrisp; visible: root.pictures.length > 0
                        Layout.topMargin: Theme.s4
                        text: qsTr("OR PICK ONE OF YOUR NEWEST PICTURES"); color: Theme.swLabel
                        font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.letterSpacing: 1.4
                    }
                    Row {
                        spacing: Theme.s4
                        Repeater {
                            model: root.pictures
                            RoseFace {
                                id: pt
                                required property string modelData
                                plain: true; small: true; roseRadius: 32; spillA: 0; hot: pm.containsMouse || activeFocus; pressed: pm.pressed; edgeInk: hot ? Theme.swWeave : "transparent"; edgeInkW: 2
                                width: 64; height: 64; radius: 32
                                color: Theme.soften(Theme.washDim, 0.15)
                                border.width: pm.containsMouse || activeFocus ? 2 : 1
                                border.color: pm.containsMouse || activeFocus ? Theme.swWeave : Theme.swSoft(Theme.seamInk, 0.5)
                                activeFocusOnTab: true
                                Keys.onReturnPressed: root.setFace(pt.modelData)
                                Keys.onSpacePressed: root.setFace(pt.modelData)
                                Image {
                                    anchors.fill: parent; anchors.margins: 2
                                    source: "file://" + pt.modelData; sourceSize.width: 128; sourceSize.height: 128
                                    fillMode: Image.PreserveAspectCrop; asynchronous: true
                                    layer.enabled: true
                                }
                                MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.setFace(pt.modelData) }
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: cWifi
        Item {
            id: wp
            property string pass: ""
            readonly property var nets: (Sys.wifiNetworks || []).slice(0, 5)
            ColumnLayout {
                anchors.fill: parent
                spacing: Theme.s4
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: !Sys.hasWifi ? qsTr("This computer has no Wi-Fi adapter. If it is on a cable, it is already online; you can carry on.")
                         : !Sys.wifiOn ? qsTr("Wi-Fi is off. Turn it on from the quick settings (the flyout) any time.")
                         : qsTr("Pick your network. A new one asks for its password here and remembers it.")
                    color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    visible: Sys.hasWifi && Sys.wifiOn
                    Repeater {
                        model: wp.nets
                        delegate: ColumnLayout {
                            id: nr
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            readonly property bool open: Sys.wifiIsOpen(nr.modelData)
                            SetRow {
                                title: String(nr.modelData.name)
                                sub: nr.modelData.connected ? qsTr("Connected") : ((nr.open ? qsTr("Open") : qsTr("Secured")) + (nr.modelData.known ? " · " + qsTr("saved") : ""))
                                lead: SetInstWifi.WifiDisc {
                                    level: { var p = Sys.wifiPct(nr.modelData); return p >= 75 ? 4 : p >= 50 ? 3 : p >= 25 ? 2 : 1; }
                                    secured: !nr.open
                                }
                                navigates: !nr.modelData.connected
                                onActivated: Sys.wifiTap(nr.modelData)
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: Theme.s9
                                spacing: Theme.s4
                                visible: Sys.wifiJoinReq === String(nr.modelData.name)
                                SetField {
                                    id: pw
                                    Layout.fillWidth: true
                                    placeholder: qsTr("Password for %1").arg(String(nr.modelData.name))
                                    Component.onCompleted: pw.inputItem.echoMode = TextInput.Password
                                    onVisibleChanged: if (visible) { pw.text = ""; pw.inputItem.forceActiveFocus(); }
                                    onAccepted: Sys.wifiJoin(String(nr.modelData.name), pw.text)
                                }
                                SetButton {
                                    text: qsTr("Connect"); primary: true
                                    enabled: pw.text.length >= 8
                                    onClicked: Sys.wifiJoin(String(nr.modelData.name), pw.text)
                                }
                                SetButton { text: qsTr("Cancel"); ghost: true; onClicked: Sys.wifiJoinReq = "" }
                            }
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                    visible: Sys.hasWifi && Sys.wifiOn && wp.nets.length === 0
                    text: qsTr("Looking for networks…"); color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                    visible: text !== ""
                    textFormat: Text.PlainText
                    text: Sys.wifiBusy ? qsTr("Connecting to %1…").arg(Sys.wifiBusyName) : (Sys.wifiErr !== "" ? Sys.wifiErr : Sys.wifiNote)
                    color: Sys.wifiErr !== "" && !Sys.wifiBusy ? Theme.swDanger : Theme.swBody
                    font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                }
                Item { Layout.fillHeight: true }
                RowLayout {
                    visible: Sys.hasWifi && Sys.wifiOn
                    SetButton { text: qsTr("Scan again"); ghost: true; small: true; busy: rescan.running; onClicked: rescan.running = true }
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("You can skip this: networks live in the flyout and in Settings, Network.")
                        color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                }
            }
        }
    }

    Component {
        id: cWall
        Item {
            ColumnLayout {
                anchors.fill: parent
                spacing: Theme.s4
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                    text: qsTr("Click one to try it on the desktop right now. More are in Settings, Wallpaper.")
                    color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 4
                    rowSpacing: Theme.s4
                    columnSpacing: Theme.s4
                    Repeater {
                        model: root.walls.slice(0, 8)
                        delegate: RoseFace {
                            id: wt
                            plain: true; spillA: 0; ignite: false; hot: wm.containsMouse || activeFocus; pressed: wm.pressed; edgeInk: on ? Theme.swWeave : hot ? Theme.swSoft(Theme.swWeave, 0.6) : "transparent"; edgeInkW: 2
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredHeight: 100
                            radius: Theme.r1
                            color: Theme.soften(Theme.washDim, 0.12)
                            on: root.wallCurrent === wt.modelData.path
                            border.width: wt.on || wm.containsMouse || activeFocus ? 2 : 1
                            border.color: wt.on ? Theme.swWeave : (wm.containsMouse || activeFocus ? Theme.swSoft(Theme.swWeave, 0.6) : Theme.swSoft(Theme.seamInk, 0.5))
                            activeFocusOnTab: true
                            Keys.onReturnPressed: root.applyWall(wt.modelData)
                            Keys.onSpacePressed: root.applyWall(wt.modelData)
                            Image {
                                anchors.fill: parent; anchors.margins: 3
                                source: "file://" + wt.modelData.path
                                sourceSize.width: 360; sourceSize.height: 220
                                fillMode: Image.PreserveAspectCrop; asynchronous: true
                            }
                            Rectangle {
                                visible: wt.on
                                anchors { right: parent.right; bottom: parent.bottom; margins: Theme.s3 }
                                width: ck.implicitWidth + Theme.s5; height: 20; radius: 10
                                color: Theme.soften(Theme.void_, 0.82); border.width: 1; border.color: Theme.swWeave
                                Text {
                                    id: ck; anchors.centerIn: parent; renderType: Theme.textCrisp
                                    text: qsTr("In use"); color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                }
                            }
                            MouseArea { id: wm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.applyWall(wt.modelData) }
                        }
                    }
                }
                Text {
                    visible: root.walls.length === 0
                    renderType: Theme.textCrisp
                    text: qsTr("Looking for wallpapers…"); color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
            }
        }
    }

    Component {
        id: cPrivacy
        Item {
            ColumnLayout {
                anchors.fill: parent
                spacing: Theme.s4
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                    text: qsTr("Three choices. Each switch shows what this computer is doing right now and changes it as soon as you flip it. Crash reports never leave this computer. Weather location asks outside services, and Phone link talks to a phone you pair.")
                    color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
                SetRow {
                    icon: "log"
                    title: qsTr("Keep crash reports")
                    sub: pcCrash.sub
                    PrivacyChoice { id: pcCrash; kind: "crash" }
                }
                SetRow {
                    icon: "globe"
                    title: qsTr("Weather finds my place")
                    sub: pcWeather.sub
                    PrivacyChoice { id: pcWeather; kind: "weather" }
                }
                SetRow {
                    icon: "phone"
                    title: qsTr("Phone link")
                    sub: pcPhone.sub
                    PrivacyChoice { id: pcPhone; kind: "phone" }
                }
                Item { Layout.fillHeight: true }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("More is in Settings, Privacy.")
                    color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                }
            }
        }
    }

    Component {
        id: cKeys
        Item {
            readonly property var rows: [
                { k: ["Super"],                  t: qsTr("Start"),               s: qsTr("Open Start. Type to search apps, files and settings.") },
                { k: ["Super", "/"],             t: qsTr("Every shortcut"),       s: qsTr("The full, searchable list of what the keys do right now.") },
                { k: ["Alt", "Tab"],             t: qsTr("Switch windows"),       s: qsTr("Hold Alt and tap Tab to move between open windows.") },
                { k: ["Super", "D"],             t: qsTr("Show the desktop"),     s: qsTr("Hide everything to see the desktop; again to bring it back.") },
                { k: ["Super", "Shift", "D"],    t: qsTr("Run a command"),        s: qsTr("A quick line to run a program by name.") }
            ]
            ColumnLayout {
                anchors.fill: parent
                spacing: Theme.s4
                Repeater {
                    model: parent.parent.rows
                    delegate: RowLayout {
                        id: kr
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.s6
                        Row {
                            Layout.preferredWidth: 230
                            spacing: Theme.s3
                            Repeater {
                                model: kr.modelData.k
                                delegate: RoseFace {
                                    id: kc
                                    required property string modelData
                                    plain: true; small: true; still: true; spillA: 0; edgeInk: Theme.swSoft(Theme.swWeave, 0.7)
                                    height: 30; width: Math.max(34, kt.implicitWidth + Theme.s6); radius: Theme.r1
                                    color: Theme.swSoft(Theme.washInk, 0.06)
                                    border.width: 1; border.color: Theme.swSoft(Theme.swWeave, 0.7)
                                    Text {
                                        id: kt; anchors.centerIn: parent; renderType: Theme.textCrisp
                                        text: kc.modelData; color: Theme.swText; font.family: Theme.fNum; font.pixelSize: Theme.tLabel
                                    }
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text { renderType: Theme.textCrisp; text: kr.modelData.t; color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tHead }
                            Text {
                                Layout.fillWidth: true; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                                text: kr.modelData.s; color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                            }
                        }
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }
    }

    Component {
        id: cDone
        Item {
            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width
                spacing: Theme.s6
                Text {
                    Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                    text: qsTr("That's everything.")
                    color: Theme.swText; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle
                }
                Text {
                    Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; renderType: Theme.textCrisp; lineHeight: 1.25
                    text: qsTr("Want a quick look around? The tour points at the real Start button, search, the flyout, the widgets, Task View and Settings, one at a time. Help has it any time under Take the tour.")
                    color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
                SetButton {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Take the tour")
                    icon: "help"
                    onClicked: { root.writeFlag("finished"); Bus.openTour(); }
                }
            }
        }
    }

    IpcHandler {
        target: "welcome"
        function ready(): string { return "ready"; }
        function open(): string { return show(); }
        function show(): string { Bus.openWelcome(); return "welcome"; }
        function hide(): string { Bus.closeWelcome(); return "hidden"; }
        function go(i: string): string { root.go(parseInt(i)); return "step " + root.step + " " + root.stepKey; }
        function next(): string { root.next(); return "step " + root.step + " " + root.stepKey; }
        function state(): string {
            return JSON.stringify({ open: Bus.welcomeOpen, step: root.step, key: root.stepKey, steps: root.steps.length,
                                    flag: root.flagPath, wifi: Sys.hasWifi, walls: root.walls.length, pictures: root.pictures.length });
        }
    }
}
