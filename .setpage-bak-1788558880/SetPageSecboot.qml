pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & Security ▸ Secure Boot.
// Read-only firmware facts. No mokutil in a terminal. No key enrolment UI
// that would lie about being able to change it from here.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Secure Boot")
    blurb: qsTr("A firmware report. This page cannot turn Secure Boot on or enrol keys.")

    property string sb: ""
    property string efi: "0"
    property string tpm: "0"
    property string lastNote: ""

    Component.onCompleted: proc.running = true

    Process {
        id: proc
        running: false
        // TRK-3451: these were `echo efi\t1` — the shell strips the backslash
        // (an unquoted `\t` is just `t`), so no line ever carried a real TAB
        // and the parser below matched nothing: every machine read "Not UEFI",
        // SB "—", TPM "NO" forever, with exit 0 so lastNote never fired.
        // printf is how SetPageSecurity gathers the same facts, and it works.
        command: ["sh", "-c",
            'if [ -d /sys/firmware/efi ]; then printf "%s\\t%s\\n" efi 1; else printf "%s\\t%s\\n" efi 0; fi\n'
          + 'if [ -d /sys/class/tpm/tpm0 ]; then printf "%s\\t%s\\n" tpm 1; else printf "%s\\t%s\\n" tpm 0; fi\n'
          + 'p=/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c\n'
          + 'if [ -r "$p" ]; then printf "%s\\t%s\\n" sb "$(od -An -t u1 "$p" 2>/dev/null | awk "{print \\$NF}")"; else printf "%s\\t%s\\n" sb ""; fi\n']
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var t = lines[i].indexOf("\t");
                    if (t < 0) continue;
                    var k = lines[i].slice(0, t);
                    var v = lines[i].slice(t + 1);
                    if (k === "efi") page.efi = v;
                    else if (k === "tpm") page.tpm = v;
                    else if (k === "sb") page.sb = v;
                }
            }
        }
        onExited: function (code) {
            if (code !== 0)
                page.lastNote = "Firmware state could not be read.";
        }
    }

    SetCard {
        heading: qsTr("Firmware")
        tone: page.tone
        note: qsTr("Read from sysfs. Enrolling keys, turning Secure Boot on or off, and MOK live in the firmware setup. There is no Enable button here because it could not apply.")

        SetIceFace {
            kicker: qsTr("FIRMWARE")
            reading: page.efi === "1" ? "UEFI" : "—"
            caption: page.efi === "1" ? "UEFI" : qsTr("Not UEFI")
        }

        SetIceFace {
            kicker: qsTr("SECURE BOOT")
            reading: page.sb === "1" ? qsTr("ON") : (page.sb === "0" ? qsTr("OFF") : "—")
            caption: page.efi !== "1"
                     ? "This firmware has no EFI variables to read"
                     : (page.sb === "1" ? "The firmware reports it is on"
                        : (page.sb === "0" ? "The firmware reports it is off"
                           : "Could not read the SecureBoot variable"))
            selected: page.sb === "1"
        }

        SetIceFace {
            compact: true
            kicker: "TPM"
            reading: page.tpm === "1" ? qsTr("YES") : qsTr("NO")
            caption: page.tpm === "1" ? qsTr("Present") : qsTr("Not detected")
            selected: page.tpm === "1"
        }

        SetIceFace {
            compact: true
            kicker: qsTr("SECURITY")
            caption: qsTr("Lock now, encryption, firewall, scan")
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
