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
    blurb: qsTr("A report from the firmware. This page cannot turn Secure Boot on or add keys.")

    property string sb: ""
    property string efi: "0"
    property string tpm: "0"
    property string lastNote: ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        proc.running = true;
    }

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
                page.lastNote = qsTr("Firmware state could not be read.");
        }
    }

    // ══ the page (suxyn batch 4, Direction A) ══════════════════════════
    // Secure Boot is said ONCE (it was the summary chip and a Firmware row again); the shield
    // follows it: security-high when on, security-low when off, security-medium when unread.
    SetCard {
        heading: qsTr("Secure Boot")
        tone: page.tone
        note: qsTr("Adding keys and turning Secure Boot on or off are done in the firmware setup screen, not here.")

        SetRow {
            disc: page.sb === "1" ? "security-high" : (page.sb === "0" ? "security-low" : "security-medium")
            icon: "shield"
            implicitHeight: Theme.gramRowHero
            title: qsTr("Secure Boot")
            sub: page.lastNote !== "" ? page.lastNote
                 : page.efi !== "1" ? qsTr("This computer starts with legacy BIOS, which has no Secure Boot")
                 : (page.sb === "1" ? qsTr("The firmware reports it is on · only signed start-up code runs")
                    : (page.sb === "0" ? qsTr("The firmware reports it is off · it is turned on in the firmware setup screen")
                       : qsTr("Could not read Secure Boot status from the firmware")))
            chip: page.efi !== "1" ? qsTr("Not available") : (page.sb === "1" ? qsTr("On") : (page.sb === "0" ? qsTr("Off") : qsTr("Unknown")))
            chipTone: page.sb === "1" ? "ok" : (page.sb === "0" ? "warn" : "dim")
        }
    }

    SetCard {
        heading: qsTr("Firmware")
        tone: page.tone

        SetRow {
            icon: "chip"
            title: qsTr("Firmware type")
            sub: page.efi === "1" ? qsTr("This computer starts with UEFI") : qsTr("This computer starts with legacy BIOS, not UEFI")
            valueText: page.efi === "1" ? qsTr("UEFI") : qsTr("Legacy BIOS")
        }

        SetRow {
            icon: "chip"
            title: qsTr("TPM")
            sub: page.tpm === "1" ? qsTr("A security chip is present · keys are not added from here")
                                  : qsTr("No security chip was found")
            valueText: page.tpm === "1" ? qsTr("Present") : qsTr("Not found")
        }

        SetRow {
            icon: "shield"
            title: qsTr("Security")
            sub: qsTr("Lock now, encryption and firewall")
            navigates: true
            onActivated: Bus.openSettings("security")
        }
    }
}
