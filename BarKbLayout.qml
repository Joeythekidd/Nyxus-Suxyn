pragma ComponentBehavior: Bound
// Nyxus Suxyn — the bar's keyboard-layout indicator (Q-023 inp-layouts).
// Shows the layout being typed with ("US", "DE", "ES") while more than one is set in
// Settings ▸ Keyboard/Language (the `kb_layout` key, "us,de"); with one layout there is
// nothing to indicate and the chip takes no room. Click = next layout. The active layout
// comes from Hyprland's own `activelayout` event + `hyprctl devices -j` (read once per
// switch, never polled); xkb's own names (base.lst) turn "English (US)" back into "us".
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick

Item {
    id: chip
    readonly property string layouts: SettingsStore.stringValue("kb_layout", "us")
    readonly property var codes: chip.layouts.split(",").filter(function (x) { return x !== ""; })
    readonly property bool multi: chip.codes.length > 1
    property string activeName: ""          // "English (US)" as Hyprland reports it
    property var names: ({})                // code -> xkb name
    readonly property string activeCode: {
        for (var i = 0; i < chip.codes.length; ++i)
            if (chip.names[chip.codes[i]] === chip.activeName) return chip.codes[i];
        // xkb names can carry a variant suffix; fall back to the nearest prefix match, then the name itself
        for (var j = 0; j < chip.codes.length; ++j) {
            var n = String(chip.names[chip.codes[j]] || "");
            if (n !== "" && chip.activeName.indexOf(n) === 0) return chip.codes[j];
        }
        return "";
    }
    readonly property string label: {
        var c = chip.activeCode;
        if (c === "") {
            var m = /\(([^)]+)\)/.exec(chip.activeName);
            c = m ? m[1] : chip.activeName.slice(0, 2);
        }
        return String(c).slice(0, 3).toUpperCase();
    }
    readonly property string caption: chip.activeName !== ""
        ? qsTr("Typing: %1 · click for the next layout").arg(chip.activeName)
        : qsTr("Keyboard layout · click for the next one")
    signal hoverChanged(bool on)

    visible: chip.multi
    width: chip.multi ? Math.max(22, lab.implicitWidth + 10) : 0
    height: 26
    Accessible.role: Accessible.Button
    Accessible.name: chip.caption

    Text {
        id: lab
        anchors.centerIn: parent
        renderType: Theme.textCrisp
        text: chip.label
        font.family: Theme.uiFont(Theme.typePx(11))
        font.pixelSize: Theme.typePx(11)
        font.weight: Font.DemiBold
        font.letterSpacing: 0.6
        color: Theme.text
        opacity: hov.hovered ? 1.0 : 0.78
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
    }
    HoverHandler {
        id: hov
        cursorShape: Qt.PointingHandCursor
        onHoveredChanged: chip.hoverChanged(hovered)
    }
    TapHandler { onTapped: switcher.running = true }

    Process {
        id: namesProc
        running: chip.multi
        command: ["sh", "-c",
            'f=/usr/share/X11/xkb/rules/base.lst; [ -r "$f" ] || exit 0; '
          + 'awk \'/^! layout/{f=1;next} /^!/{f=0} f && NF>1 { c=$1; $1=""; sub(/^ +/,""); print c "\\t" $0 }\' "$f"']
        stdout: StdioCollector {
            onStreamFinished: {
                var out = {}, lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var t = lines[i].indexOf("\t");
                    if (t > 0) out[lines[i].slice(0, t)] = lines[i].slice(t + 1).trim();
                }
                chip.names = out;
            }
        }
    }
    Process {
        id: reader
        running: false
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var ks = JSON.parse(String(this.text)).keyboards || [], m = "";
                    for (var i = 0; i < ks.length; ++i)
                        if (ks[i].main) { m = String(ks[i].active_keymap || ""); break; }
                    if (m === "" && ks.length > 0) m = String(ks[ks.length - 1].active_keymap || "");
                    chip.activeName = m;
                } catch (e) { chip.activeName = ""; }
            }
        }
    }
    // `switchxkblayout` is a hyprctl REQUEST, not a keyword or a dispatcher, so HyprCompat has nothing to
    // translate: 0.57.2 keeps it unchanged (hyprctl usage "switchxkblayout <device> <cmd>"; the compositor
    // still answers /switchxkblayout). Same argv on 0.56 and 0.57.
    Process {
        id: switcher
        running: false
        command: ["hyprctl", "switchxkblayout", "all", "next"]
        onExited: readLater.restart()
    }
    Timer { id: readLater; interval: 150; onTriggered: { reader.running = false; reader.running = true; } }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name === "activelayout" && chip.multi) readLater.restart();
        }
    }
    onMultiChanged: if (chip.multi) readLater.restart()
    Component.onCompleted: if (chip.multi) readLater.restart()
}
