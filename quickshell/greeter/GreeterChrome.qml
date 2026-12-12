pragma ComponentBehavior: Bound
// Nyxus Suxyn — the greeter's chrome. Clock, battery, network, power.
//
// Deliberately self-contained: the greeter runs as the `greeter` user, before
// any session exists, so it cannot lean on Sys.qml (which drives itself from a
// user session's process tree) or on Prefs (which reads the owner's settings
// store in a home directory this user cannot see). Everything here reads sysfs
// and /proc directly, which are world-readable and present at greeter time.
//
// 12-HOUR CLOCK ON PURPOSE. ReGreet was configured `%H:%M` — 24-hour — which
// contradicts the owner's standing preference that every other clock in the
// build follows (Prefs.timeFmt, TRK-3728). The greeter is the first clock he
// sees each day; it should not be the one that disagrees.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Item {
    id: chrome

    signal power(string what)
    signal pickSession(string exec)
    signal switchUser()
    // the session list + the chosen one come from Greeter.qml (the selection logic stays there)
    property var sessions: []
    property string sessionCmd: ""

    // one menu: sessions (only when there is a choice) · Switch user · Shut down / Restart / Sleep
    readonly property var menuModel: {
        var m = [];
        if (sessions.length > 1) {
            m.push({ kind: "head", tip: qsTr("Session") });
            for (var i = 0; i < sessions.length; i++)
                m.push({ kind: "session", tip: sessions[i].name, exec: sessions[i].exec });
            m.push({ kind: "sep" });
        }
        m.push({ kind: "action", what: "switch", glyph: "⇄", tip: qsTr("Switch user") });
        m.push({ kind: "sep" });
        m.push({ kind: "action", what: "poweroff", glyph: "⏻", tip: qsTr("Shut down") });
        m.push({ kind: "action", what: "reboot",   glyph: "⟳", tip: qsTr("Restart") });
        m.push({ kind: "action", what: "suspend",  glyph: "☾", tip: qsTr("Sleep") });
        return m;
    }

    // ── THE CHROME FOLLOWED NEITHER LOOK ──────────────── owner, TRK-4200 ───
    // He sent the login screen back twice. The second time the complaint was
    // the sky; this is the thing I found while proving the sky was fixed.
    //
    // The clock read PALE BLUE on a screen whose every other element had been
    // moved to ember. Measured off the capture rather than guessed, because a
    // glyph edge lies: 1,697 pixels of the clock's INTERIOR (min channel >120,
    // which excludes every antialiased edge) averaged rgb(194,203,223) —
    // R−B = −28.9, hue 222°. For contrast the cool/warm edge split was
    // 2372/828, nothing like the balanced pairing a subpixel fringe produces.
    // This mattered: earlier in this same theme pass I nearly "fixed" a font
    // renderer over a media-player line that turned out to be pure fringe, so
    // the interior-pixel test is now the standing bar before believing a
    // colour. This one cleared it. The clock really was blue.
    //
    // WHY IT ESCAPED THE MAGMA PASS, which is the part worth writing down:
    // this file's own header says it is "deliberately self-contained" so the
    // greeter can run before a session exists without leaning on Sys.qml or
    // Prefs. That reasoning is sound and is NOT being reverted — but it was
    // applied one step too widely. Sys and Prefs are unreachable at greeter
    // time because they read a process tree and a home directory the greeter
    // user has neither of. `Theme` is not in that category: it is a plain
    // singleton, `Greeter.qml` beside this file already reads Theme.lookMagma
    // and Theme.paintLayers, and install-greeter.sh GENERATES the greeter out
    // of quickshell/ precisely so the shell's real Theme.qml is the one that
    // ships. Self-containment against session state got silently applied to
    // theme state too, and so six colours sat outside every sweep.
    //
    // ⚠ THE ICE ARM IS BYTE-IDENTICAL TO WHAT WAS HERE. Two of these turned
    // out to already BE Theme values under ICE — "#c9d0e8" is exactly
    // Theme.textMuted's ICE arm and "#edf1ff" is exactly Theme.keepText's — which
    // is good evidence this file was forked off the tokens rather than picked
    // independently. The other four have no exact token, so the ICE literal
    // is kept verbatim rather than snapped to the nearest one. Making ICE
    // "tidier" was never asked for and I have no ICE capture to check it
    // against; the whole point of this change is the login screen matching
    // the theme, not two themes both moving at once.
    readonly property bool _magma: Theme.lookMagma
    // Clock. Core Text under MAGMA: the spec's crisp cream, because the clock
    // is the largest and most-read thing on the screen.
    readonly property color text: _magma ? Theme.keepText : "#c9d0e8"
    // Date, network, battery, resting power glyphs. Secondary Text: the ash
    // grey the spec asks descriptions to fade to.
    readonly property color dim: _magma ? Theme.keepTextDim : "#7a869f"
    // Power buttons on hover. Base Crust ground, Cooling Rock frame — the
    // spec's "group sections using the dark rust to separate them
    // structurally", at the smallest scale in the build.
    readonly property color hoverFill: _magma ? Theme.keepElevated : "#16222a"
    readonly property color hoverEdge: _magma ? Theme.lookSeam : "#2b4450"
    readonly property color restEdge:  _magma ? Theme.keepSurface  : "#1a2830"
    readonly property color hoverText: _magma ? Theme.keepText     : "#edf1ff"
    readonly property int pad: 34

    // ── clock ────────────────────────────────────────────────────────────────
    property string timeText: ""
    property string dateText: ""
    Timer {
        running: true
        repeat: true
        interval: 1000
        triggeredOnStart: true
        onTriggered: {
            var d = new Date();
            chrome.timeText = Qt.formatDateTime(d, "h:mm AP");
            chrome.dateText = Qt.formatDateTime(d, "dddd, d MMMM");
        }
    }

    ColumnLayout {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: chrome.pad
        spacing: 2

        Text {
            text: chrome.timeText
            color: chrome.dim
            font.family: Theme.fUi
            font.weight: Font.Light
            font.pixelSize: 30
            font.letterSpacing: 2.0
        }
        Text {
            text: chrome.dateText
            color: chrome.dim
            opacity: 0.75
            font.family: Theme.fUi
            font.weight: Font.Light
            font.pixelSize: Theme.typePx(12)
            font.letterSpacing: 1.6
        }
    }

    // ── battery + network ────────────────────────────────────────────────────
    // One shell pass every 5 s. sysfs only: no nvidia-smi, no `iw`, nothing that
    // spawns a heavy child on a machine that has not logged in yet.
    property string battText: ""
    property string netText: ""

    Process {
        id: probe
        running: false
        command: ["sh", "-c",
            "b=/sys/class/power_supply; cap=; st=; "
          + "for d in $b/BAT*; do [ -r \"$d/capacity\" ] || continue; "
          + "cap=$(cat \"$d/capacity\"); st=$(cat \"$d/status\" 2>/dev/null); break; done; "
          + "echo \"${cap:--} ${st:--}\"; "
          + "ifn=-; spd=0; knd=-; "
          + "for d in /sys/class/net/*; do n=$(basename \"$d\"); "
          + "case \"$n\" in lo|veth*|docker*|br-*|virbr*) continue ;; esac; "
          + "[ \"$(cat \"$d/carrier\" 2>/dev/null)\" = 1 ] || continue; "
          + "if [ -d \"$d/wireless\" ]; then k=wifi; else k=wired; fi; "
          + "s=$(cat \"$d/speed\" 2>/dev/null | tr -dc 0-9); [ -n \"$s\" ] || s=0; "
          + "if [ \"$ifn\" = - ] || { [ \"$knd\" = wifi ] && [ \"$k\" = wired ]; }; then "
          + "ifn=$n; spd=$s; knd=$k; fi; done; echo \"$ifn $spd $knd\""]
        stdout: StdioCollector {
            onStreamFinished: {
                var L = String(this.text || "").trim().split("\n");
                if (L.length > 0) {
                    var b = L[0].trim().split(" ");
                    if (b[0] && b[0] !== "-") {
                        var charging = (b[1] || "").toLowerCase().indexOf("charg") === 0;
                        chrome.battText = b[0] + "%" + (charging ? " ⚡" : "");
                    } else {
                        chrome.battText = "";
                    }
                }
                if (L.length > 1) {
                    var n = L[1].trim().split(" ");
                    if (n[0] && n[0] !== "-") {
                        var mb = parseInt(n[1], 10);
                        chrome.netText = n[2] === "wifi"
                            ? "Wi-Fi"
                            : (mb >= 1000 ? (mb / 1000) + " Gb/s"
                                          : (mb > 0 ? mb + " Mb/s" : "Wired"));
                    } else {
                        chrome.netText = qsTr("Offline");
                    }
                }
            }
        }
    }
    Timer {
        running: true
        repeat: true
        interval: 5000
        triggeredOnStart: true
        onTriggered: if (!probe.running) probe.running = true
    }

    ColumnLayout {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: chrome.pad
        spacing: 6

        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: 16
            Text {
                visible: chrome.netText !== ""
                text: chrome.netText
                color: chrome.dim
                font.family: Theme.fUi
                font.pixelSize: Theme.typePx(12)
                font.letterSpacing: 1.2
            }
            Text {
                visible: chrome.battText !== ""
                text: chrome.battText
                color: chrome.dim
                font.family: Theme.fUi
                font.pixelSize: Theme.typePx(12)
                font.letterSpacing: 1.2
            }
        }

        // ONE power button; its menu lists the same three commands as before
        Item {
            id: powerBtn
            Layout.alignment: Qt.AlignRight
            width: 34; height: 34
            property bool open: false

            Rectangle {
                anchors.fill: parent
                radius: 8
                color: (hov.hovered || powerBtn.open) ? chrome.hoverFill : "transparent"
                border.width: 1
                border.color: (hov.hovered || powerBtn.open) ? chrome.hoverEdge : chrome.restEdge
                Behavior on color { ColorAnimation { duration: 120 } }
                Text {
                    anchors.centerIn: parent
                    text: "⏻"
                    color: (hov.hovered || powerBtn.open) ? chrome.hoverText : chrome.dim
                    font.pixelSize: Theme.typePx(16)
                }
                HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: powerBtn.open = !powerBtn.open }
            }

            // menu opens upward from the button
            Rectangle {
                id: menu
                visible: powerBtn.open
                anchors.right: parent.right
                anchors.bottom: parent.top
                anchors.bottomMargin: 8
                width: 200
                height: menuCol.implicitHeight + 12
                radius: 10
                color: Theme.soften(Theme.keepVoid_, 0.92)
                border.width: 1
                border.color: chrome.hoverEdge
                focus: powerBtn.open
                Keys.onEscapePressed: powerBtn.open = false

                Column {
                    id: menuCol
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 2
                    Repeater {
                        model: chrome.menuModel
                        delegate: Rectangle {
                            id: item
                            required property var modelData
                            readonly property bool isSep: modelData.kind === "sep"
                            readonly property bool isHead: modelData.kind === "head"
                            readonly property bool picked: modelData.kind === "session"
                                                           && chrome.sessionCmd === modelData.exec
                            width: parent.width
                            height: isSep ? 9 : (isHead ? 26 : 34)
                            radius: 7
                            color: (!isSep && !isHead && ih.hovered) ? chrome.hoverFill : "transparent"
                            Rectangle {
                                visible: item.isSep
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left; anchors.right: parent.right
                                anchors.leftMargin: 8; anchors.rightMargin: 8
                                height: 1
                                color: chrome.restEdge
                            }
                            Text {
                                visible: item.isHead
                                anchors.left: parent.left; anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: item.modelData.tip || ""
                                color: chrome.dim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.typePx(10)
                                font.letterSpacing: 2.0
                                font.capitalization: Font.AllUppercase
                            }
                            Row {
                                visible: !item.isSep && !item.isHead
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                spacing: 10
                                Text {
                                    width: 16
                                    horizontalAlignment: Text.AlignHCenter
                                    text: item.modelData.kind === "session" ? (item.picked ? "●" : "○")
                                                                           : (item.modelData.glyph || "")
                                    color: item.picked ? "#D96B3C" : (ih.hovered ? chrome.hoverText : chrome.dim)
                                    font.pixelSize: Theme.typePx(item.modelData.kind === "session" ? 11 : 15)
                                }
                                Text {
                                    text: item.modelData.tip || ""
                                    color: item.picked || ih.hovered ? chrome.hoverText : chrome.dim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.typePx(13)
                                    font.letterSpacing: 1.0
                                }
                            }
                            HoverHandler { id: ih; enabled: !item.isSep && !item.isHead; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                enabled: !item.isSep && !item.isHead
                                onTapped: {
                                    if (item.modelData.kind === "session") {
                                        chrome.pickSession(item.modelData.exec);
                                        return;                      // keep the menu open: pick, then close with Esc/click
                                    }
                                    powerBtn.open = false;
                                    if (item.modelData.what === "switch") chrome.switchUser();
                                    else chrome.power(item.modelData.what);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
