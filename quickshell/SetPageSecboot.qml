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

    // T-0244: "" means NOT READ YET — the page opens saying it is checking, never on
    // "No Secure Boot here" / TPM "None" for a machine nobody has looked at (four faces).
    property string sb: ""
    property string efi: ""
    property string tpm: ""
    property bool probed: false       // a whole answer to the question of THIS look
    property bool failed: false       // it went wrong, or did not come in time
    property string lastNote: ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: page.reread()

    Component.onCompleted: page.reread()

    // shown again, or Try again: what the last look said is over until the firmware has answered this one
    function reread() {
        page.sb = ""; page.efi = ""; page.tpm = "";
        page.probed = false; page.failed = false; page.lastNote = "";
        proc.fresh();
    }

    // T-0244 · an answer counts only when it was asked for since the page was shown (the rule of Firewall and Updates).
    // fresh() ends a run still under way, whose answer is not used, and asks anew. After `readLimit` the question has
    // failed, whether its tool ever ends or not. `answered` comes once per question; code 0 is a tool that ended well.
    property int readLimit: 15000
    component Reading: Process {
        id: rd
        property bool waiting: false
        property bool _again: false
        property int _code: -1
        property string _out: ""
        signal answered(int code, string text)
        function fresh() {
            rd.waiting = true;
            rd._limit.restart();
            if (rd.running) { rd._again = true; rd.running = false; }
            else rd.running = true;
        }
        property Timer _limit: Timer {
            interval: page.readLimit
            onTriggered: {
                rd.waiting = false; rd._again = false;
                if (rd.running) rd.signal(9);
                rd.answered(-2, "");
            }
        }
        stdout: StdioCollector { onStreamFinished: rd._out = String(this.text) }
        onExited: function (code, status) { rd._code = code === 0 && Number(status) !== 0 ? -1 : code; }
        onRunningChanged: {
            if (rd.running) return;
            const c = rd._code, t = rd._out;
            rd._code = -1; rd._out = "";
            if (rd._again) { rd._again = false; rd.running = true; return; }
            if (!rd.waiting) return;
            rd.waiting = false;
            rd._limit.stop();
            rd.answered(c, t);
        }
    }

    Reading {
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
        onAnswered: function (code, text) {
            var lines = text.split("\n"), got = {};
            for (var i = 0; i < lines.length; ++i) {
                var t = lines[i].indexOf("\t");
                if (t < 0) continue;
                var k = lines[i].slice(0, t);
                var v = lines[i].slice(t + 1);
                if (k === "sb" || ((k === "efi" || k === "tpm") && (v === "0" || v === "1"))) got[k] = v;
            }
            // only the WHOLE answer, all three lines, is a read. A cut one (one line of three) read as "TPM None"
            // for a machine with one.
            if (code !== 0 || got.efi === undefined || got.tpm === undefined || got.sb === undefined) { page.unread(); return; }
            page.efi = got.efi;
            page.tpm = got.tpm;
            page.sb = got.sb;
            page.probed = true;
        }
    }
    // a read that went wrong leaves no old fact standing, not even as the shield's drawing
    function unread() {
        page.sb = ""; page.efi = ""; page.tpm = "";
        page.failed = true;
        page.lastNote = qsTr("Firmware state could not be read.");
    }
    // no answer yet: at the first look and at every later one
    readonly property bool checking: !probed && !failed

    // ══ the page (suxyn batch 4, Direction A) ══════════════════════════
    // Secure Boot is said ONCE (it was the summary chip and a Firmware row again); the shield
    // follows it: security-high when on, security-low when off, security-medium when unread.
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            // the shield is drawn on or off only when the firmware said so; anything else is the neutral drawing
            art: "shield"; artState: ({ m: 1, n: page.sb === "1" ? 1 : 0, wait: page.sb !== "1" && page.sb !== "0" })
            title: page.failed ? qsTr("Could not be checked")
                 : page.checking ? qsTr("Asking the firmware…")
                 : page.sb === "1" ? qsTr("Secure Boot is on") : page.sb === "0" ? qsTr("Secure Boot is off") : page.efi !== "1" ? qsTr("No Secure Boot here") : qsTr("Not reported")
            status: page.failed ? qsTr("Not read") : page.checking ? qsTr("Checking…") : page.sb === "1" ? qsTr("Verified start") : page.sb === "0" ? qsTr("Open start") : qsTr("Unknown")
            statusTone: page.failed ? "warn" : page.sb === "1" && !page.checking ? "ok" : "dim"
            sub: page.failed ? qsTr("The firmware answer did not come. Secure Boot may still be on; this page just cannot see it.")
               : page.checking ? qsTr("Reading the firmware's own report of this start")
               : page.sb === "1" ? qsTr("Only a signed system can start this computer") : page.sb === "0" ? qsTr("Any system on a drive can start this computer. It is changed in the firmware menu, not here.") : qsTr("The firmware gave no answer")
            note: page.lastNote
            reads: page.checking || page.failed ? [
                { label: qsTr("Firmware"), value: "—", note: page.failed ? qsTr("could not be read") : qsTr("not read yet") },
                { label: qsTr("TPM"), value: "—", note: page.failed ? qsTr("could not be read") : qsTr("not read yet") } ] : [
                { label: qsTr("Firmware"), value: page.efi === "1" ? "UEFI" : qsTr("Legacy"), note: page.efi === "1" ? qsTr("the modern kind") : qsTr("cannot verify a start") },
                { label: qsTr("TPM"), value: page.tpm === "1" ? qsTr("Here") : qsTr("None"), note: page.tpm === "1" ? qsTr("a safe place for keys") : qsTr("no chip for keys") } ]
            SetButton { text: qsTr("Try again"); icon: "refresh"; visible: page.failed; onClicked: page.reread() }
            SetButton { text: qsTr("Security"); icon: "shield"; onClicked: Bus.openSettings("security") }
            SetButton { text: qsTr("About"); icon: "info"; onClicked: Bus.openSettings("about") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Secure Boot")
            tone: page.tone
            note: qsTr("Adding keys and turning Secure Boot on or off are done in the firmware setup screen, not here.")

            SetRow {
                disc: page.checking || page.failed ? "security-medium" : page.sb === "1" ? "security-high" : (page.sb === "0" ? "security-low" : "security-medium")
                icon: "shield"
                implicitHeight: Theme.gramRowHero
                title: qsTr("Secure Boot")
                sub: page.failed ? qsTr("The firmware answer did not come. Secure Boot may still be on; this page just cannot see it.")
                     : page.checking ? qsTr("Asking the firmware…")
                     : page.efi !== "1" ? qsTr("This computer starts with legacy BIOS, which has no Secure Boot")
                     : (page.sb === "1" ? qsTr("The firmware reports it is on · only signed start-up code runs")
                        : (page.sb === "0" ? qsTr("The firmware reports it is off · it is turned on in the firmware setup screen")
                           : qsTr("Could not read Secure Boot status from the firmware")))
                chip: page.failed ? qsTr("Not read") : page.checking ? qsTr("Checking…") : page.efi !== "1" ? qsTr("Not available") : (page.sb === "1" ? qsTr("On") : (page.sb === "0" ? qsTr("Off") : qsTr("Unknown")))
                chipTone: page.failed ? "warn" : page.sb === "1" && !page.checking ? "ok" : (page.sb === "0" && !page.checking ? "warn" : "dim")
            }
        } }

    SetCard {
        heading: qsTr("Firmware")
        tone: page.tone

        SetRow {
            icon: "chip"
            title: qsTr("Firmware type")
            sub: page.failed ? qsTr("Could not be read") : page.checking ? qsTr("Reading…")
               : page.efi === "1" ? qsTr("This computer starts with UEFI") : qsTr("This computer starts with legacy BIOS, not UEFI")
            valueText: page.checking || page.failed ? "—" : page.efi === "1" ? qsTr("UEFI") : qsTr("Legacy BIOS")
        }

        SetRow {
            icon: "chip"
            title: qsTr("TPM")
            sub: page.failed ? qsTr("Could not be read") : page.checking ? qsTr("Reading…")
               : page.tpm === "1" ? qsTr("A security chip is present · keys are not added from here")
                                  : qsTr("No security chip was found")
            valueText: page.checking || page.failed ? "—" : page.tpm === "1" ? qsTr("Present") : qsTr("Not found")
        }

        SetRow {
            icon: "refresh"
            visible: page.failed
            title: qsTr("Try again")
            sub: qsTr("Ask the firmware once more")
            navigates: true
            onActivated: page.reread()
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
