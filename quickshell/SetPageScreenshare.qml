pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy ▸ Screen Sharing (TRK-4243).
//
// xdg-desktop-portal-hyprland already ships the chooser this stack should use:
// hyprland-share-picker. Building a second picker in Quickshell would not be
// called by sandboxed apps and would therefore be another decorative setting.
// This page verifies the real portal path and tells the user where the chooser
// appears: at request time, owned by the portal.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Screen sharing")
    blurb: qsTr("The window that appears when an app asks to share your screen.")

    property bool checked: false
    property bool ok: false
    // T-0244: the check FAILING is its own face. Before, a dead helper left picker/portal
    // empty and the page said "Needs a part" / "not installed" about parts nobody looked at.
    property bool failed: false
    property string picker: ""
    property string portal: ""
    property string interfaces: ""
    property string message: ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: page.refresh()

    Component.onCompleted: page.refresh()

    // TRK-4300: the absolute /usr/local/bin path failed outright on a machine
    // whose nyxus tools live in ~/.local/bin ("Process failed to start").
    // Same PATH-with-preference idiom as SetPageDisplay (TRK-3435): the
    // shipped dir wins, the session PATH is the fallback.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    function bin() {
        return (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin") + "/nyxus-share-portal-status";
    }
    function refresh() {
        // what the last look found is over until this one has answered
        page.checked = false; page.ok = false; page.failed = false; page.message = "";
        page.picker = ""; page.portal = ""; page.interfaces = "";
        check.fresh();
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
        id: check
        running: false
        command: ["env", page.execPath, "nyxus-share-portal-status"]
        stderr: StdioCollector { id: checkErr }
        onAnswered: function (code, text) {
            var j = null;
            try { j = JSON.parse(text); } catch (e) { j = null; }
            page.checked = true;
            // `null` or `{}` is not an answer about any part: it read as "not installed"
            if (j && typeof j.ok === "boolean" && typeof j.picker === "string" && typeof j.interfaces === "string") {
                page.ok = j.ok;
                page.picker = j.picker;
                page.portal = String(j.portal || "");
                page.interfaces = j.interfaces;
                page.message = String(j.summary || "");
                return;
            }
            var said = code === -2 ? "" : String(checkErr.text || "").trim();
            page.failed = true;
            page.message = said !== "" ? said : code > 0 ? qsTr("The sharing check stopped (error %1)").arg(code) : qsTr("Could not check screen sharing.");
        }
    }

    // ══ the page (suxyn batch 4, Direction A) ══════════════════════════
    // One summary row says whether sharing will work (it was the summary and the Chooser section's
    // first row saying the same thing); the check is a row with its button in it; the parts are named
    // in words, with the file name only at the end of the caption (the captions were bare paths).
    function base(p) { var t = String(p || ""); return t.substring(t.lastIndexOf("/") + 1); }
    readonly property bool hasCast: page.interfaces.indexOf("ScreenCast") >= 0

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "cast"; artState: ({ on: page.checked && page.ok })
            title: !page.checked ? qsTr("Checking screen sharing") : page.failed ? qsTr("Could not be checked") : page.ok ? qsTr("Ready to share") : qsTr("Sharing will not work yet")
            status: !page.checked ? qsTr("Checking") : page.failed ? qsTr("Not read") : page.ok ? qsTr("Ready") : qsTr("Needs a part"); statusTone: !page.checked ? "dim" : page.failed ? "warn" : page.ok ? "ok" : "hot"
            sub: page.failed ? (page.message !== "" ? page.message : qsTr("The check itself failed. Sharing may still work; this page just cannot see it."))
               : page.ok ? qsTr("A call or a recorder asks, and you choose the screen or the window") : page.message !== "" ? page.message : qsTr("Looking for the chooser and the capture service")
            reads: !page.checked ? [] : page.failed ? [
                { label: qsTr("Chooser"), value: "—", note: qsTr("could not be read") },
                { label: qsTr("Capture"), value: "—", note: qsTr("could not be read") } ] : [
                { label: qsTr("Chooser"), value: page.picker !== "" ? qsTr("Here") : qsTr("Missing"), hot: page.picker === "", note: page.picker !== "" ? page.base(page.picker) : qsTr("asks what to share") },
                { label: qsTr("Capture"), value: page.hasCast ? qsTr("Here") : qsTr("Missing"), hot: !page.hasCast, note: page.portal !== "" ? page.base(page.portal) : qsTr("hands the picture over") } ]
            SetButton { text: qsTr("Check again"); icon: "refresh"; onClicked: page.refresh() }
            SetButton { text: qsTr("App permissions"); icon: "shield"; onClicked: Bus.openSettings("permissions") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Screen sharing")
            tone: page.tone
            note: qsTr("There is no always-open chooser here. It only appears when an app asks to share a screen or window.")

            SetRow {
                icon: "screen"
                implicitHeight: Theme.gramRowHero
                title: !page.checked ? qsTr("Checking screen sharing")
                     : page.failed ? qsTr("Could not be checked")
                     : (page.ok ? qsTr("Ready to share") : qsTr("Sharing is not set up"))
                sub: page.failed && page.message === "" ? qsTr("The check itself failed. Sharing may still work; this page just cannot see it.")
                     : page.message !== "" ? page.message
                     : qsTr("When an app asks to share your screen, a chooser appears")
                chip: !page.checked ? qsTr("Checking") : page.failed ? qsTr("Not read") : (page.ok ? qsTr("Ready") : qsTr("Missing"))
                chipTone: !page.checked ? "dim" : (page.ok && !page.failed ? "ok" : "warn")
            }

            SetRow {
                icon: "search"
                title: qsTr("Check the setup again")
                sub: qsTr("Reads what is installed · changes nothing")

                SetButton {
                    text: qsTr("Check")
                    tone: page.tone
                    busy: check.running
                    busyText: qsTr("Checking…")
                    onClicked: page.refresh()
                }
            }
        } }

    SetCard {
        heading: qsTr("What is installed")
        tone: page.tone
        note: qsTr("When an app asks to share, the chooser should appear. If either part is missing, it would not, and apps may fail to share.")

        SetRow {
            icon: "win"
            title: qsTr("Chooser")
            sub: !page.checked ? qsTr("Checking…")
                 : page.failed ? qsTr("The check failed, so whether the chooser is installed is unknown")
                 : (page.picker !== "" ? qsTr("The window that asks what to share · %1").arg(page.base(page.picker))
                                       : qsTr("The window that asks what to share is not installed"))
            valueText: !page.checked ? "" : page.failed ? "—" : (page.picker !== "" ? qsTr("Found") : qsTr("Not found"))
        }

        SetRow {
            icon: "video"
            title: qsTr("Screen capture service")
            sub: !page.checked ? qsTr("Checking…")
                 : page.failed ? qsTr("The check failed, so whether the capture service is here is unknown")
                 : (page.portal !== "" ? qsTr("Lets apps capture the screen through the desktop · %1").arg(page.base(page.portal))
                                       : qsTr("The desktop's screen capture service was not found"))
            valueText: !page.checked ? "" : page.failed ? "—" : (page.hasCast ? qsTr("Available") : qsTr("Absent"))
        }
    }
}
