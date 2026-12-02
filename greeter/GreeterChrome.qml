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
    // Theme.textMuted's ICE arm and "#edf1ff" is exactly Theme.text's — which
    // is good evidence this file was forked off the tokens rather than picked
    // independently. The other four have no exact token, so the ICE literal
    // is kept verbatim rather than snapped to the nearest one. Making ICE
    // "tidier" was never asked for and I have no ICE capture to check it
    // against; the whole point of this change is the login screen matching
    // the theme, not two themes both moving at once.
    readonly property bool _magma: Theme.lookMagma
    // Clock. Core Text under MAGMA: the spec's crisp cream, because the clock
    // is the largest and most-read thing on the screen.
    readonly property color text: _magma ? Theme.text : "#c9d0e8"
    // Date, network, battery, resting power glyphs. Secondary Text: the ash
    // grey the spec asks descriptions to fade to.
    readonly property color dim: _magma ? Theme.textDim : "#7a869f"
    // Power buttons on hover. Base Crust ground, Cooling Rock frame — the
    // spec's "group sections using the dark rust to separate them
    // structurally", at the smallest scale in the build.
    readonly property color hoverFill: _magma ? Theme.elevated : "#16222a"
    readonly property color hoverEdge: _magma ? Theme.lookSeam : "#2b4450"
    readonly property color restEdge:  _magma ? Theme.surface  : "#1a2830"
    readonly property color hoverText: _magma ? Theme.text     : "#edf1ff"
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
            color: chrome.text
            font.pixelSize: 46
            font.letterSpacing: 1.5
        }
        Text {
            text: chrome.dateText
            color: chrome.dim
            font.pixelSize: Theme.typePx(15)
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
                font.pixelSize: Theme.typePx(14)
            }
            Text {
                visible: chrome.battText !== ""
                text: chrome.battText
                color: chrome.dim
                font.pixelSize: Theme.typePx(14)
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: 10
            Repeater {
                model: [
                    { glyph: "⏻", what: "poweroff", tip: qsTr("Power off") },
                    { glyph: "⟳", what: "reboot",   tip: qsTr("Restart") },
                    { glyph: "☾", what: "suspend",  tip: qsTr("Sleep") }
                ]
                delegate: Rectangle {
                    required property var modelData
                    width: 34; height: 34; radius: 8
                    color: hov.hovered ? chrome.hoverFill : "transparent"
                    border.width: 1
                    border.color: hov.hovered ? chrome.hoverEdge : chrome.restEdge
                    Behavior on color { ColorAnimation { duration: 120 } }
                    Text {
                        anchors.centerIn: parent
                        text: parent.modelData.glyph
                        color: hov.hovered ? chrome.hoverText : chrome.dim
                        font.pixelSize: Theme.typePx(16)
                    }
                    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: chrome.power(parent.modelData.what) }
                }
            }
        }
    }
}
