pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & Security ▸ Firewall.
// Status from nyxus-secure; toggle via pkexec apply. Same engine as HEMERA
// and the wizard. No terminal, no GTK dump.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    title: qsTr("Firewall")
    blurb: qsTr("Unsolicited inbound stays out unless you opt out.")

    property string fw: "off"
    property string lastNote: ""
    property string applySpec: ""

    function reload() { st.running = true; }
    Component.onCompleted: page.reload()

    Process {
        id: st
        running: false
        command: ["env", page.execPath, "nyxus-secure", "status"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    if (lines[i].indexOf("firewall=") === 0)
                        page.fw = lines[i].slice(9).trim();
                }
            }
        }
    }

    Process {
        id: apply
        running: false
        command: ["env", page.execPath,   // TRK-3435
                  "pkexec", "nyxus-secure", "apply", page.applySpec]
        onExited: function (code) {
            page.lastNote = code === 0 ? "Firewall updated." : "Could not change the firewall.";
            page.reload();
        }
    }

    SetCard {
        heading: qsTr("Incoming")
        tone: page.tone
        note: qsTr("firewalld is the packaged backend. The installer leaves it on. Polkit asks; no terminal opens.")

        // TRK-3427: turning the firewall OFF used to be the same plain tap
        // as turning it on — no danger hue, no confirm, on the one control
        // whose off-state opens the machine to unsolicited inbound. The face
        // is the READOUT now (success ink while protecting, danger ink while
        // open), and the state change is a button: plain to turn on, the
        // build's own two-tap danger ladder to turn off.
        SetIceFace {
            kicker: qsTr("FIREWALL")
            reading: page.fw === "on" ? qsTr("ON") : qsTr("OFF")
            readingTint: page.fw === "on" ? Theme.success.body : Theme.danger
            caption: page.fw === "on" ? qsTr("Protecting this PC") : qsTr("Off — inbound is open")
            selected: page.fw === "on"
        }

        SetRow {
            title: page.fw === "on" ? qsTr("Turn the firewall off")
                                    : qsTr("Turn the firewall on")
            sub: page.fw === "on"
                 ? qsTr("Opens this machine to unsolicited inbound connections")
                 : qsTr("Unsolicited inbound stays out")

            SetButton {
                text: page.fw === "on" ? qsTr("Turn off") : qsTr("Turn on")
                danger: page.fw === "on"
                confirmText: qsTr("Click again — inbound opens")
                busy: apply.running
                onClicked: {
                    var spec = "firewall=" + (page.fw === "on" ? "off" : "on");
                    page.applySpec = spec;
                    apply.command = ["env", page.execPath,   // TRK-3435
                                     "pkexec", "nyxus-secure", "apply", spec];
                    apply.running = true;
                }
            }
        }

        SetIceFace {
            compact: true
            kicker: qsTr("MORE")
            caption: qsTr("App confinement, encrypted DNS, and MAC randomisation live on Security")
            interactive: true
            onActivated: Bus.openSettings("security")
        }

        SetIceFace {
            visible: page.lastNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.lastNote
        }
    }
}
