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
    property string picker: ""
    property string portal: ""
    property string interfaces: ""
    property string message: ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        check.running = true;
    }

    Component.onCompleted: check.running = true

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
        if (!check.running)
            check.running = true;
    }

    Process {
        id: check
        running: false
        command: ["env", page.execPath, "nyxus-share-portal-status"]
        stdout: StdioCollector {
            onStreamFinished: {
                page.checked = true;
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.ok = !!j.ok;
                    page.picker = String(j.picker || "");
                    page.portal = String(j.portal || "");
                    page.interfaces = String(j.interfaces || "");
                    page.message = String(j.summary || "");
                } catch (e) {
                    page.ok = false;
                    page.message = qsTr("Could not check screen sharing.");
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") {
                    page.checked = true;
                    page.ok = false;
                    page.message = m;
                }
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.message === "") {
                page.checked = true;
                page.ok = false;
                page.message = qsTr("The sharing check stopped (error %1)").arg(code);
            }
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
            title: !page.checked ? qsTr("Checking screen sharing") : page.ok ? qsTr("Ready to share") : qsTr("Sharing will not work yet")
            status: !page.checked ? qsTr("Checking") : page.ok ? qsTr("Ready") : qsTr("Needs a part"); statusTone: !page.checked ? "dim" : page.ok ? "ok" : "hot"
            sub: page.ok ? qsTr("A call or a recorder asks, and you choose the screen or the window") : page.message !== "" ? page.message : qsTr("Looking for the chooser and the capture service")
            reads: !page.checked ? [] : [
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
                     : (page.ok ? qsTr("Ready to share") : qsTr("Sharing is not set up"))
                sub: page.message !== "" ? page.message
                     : qsTr("When an app asks to share your screen, a chooser appears")
                chip: !page.checked ? qsTr("Checking") : (page.ok ? qsTr("Ready") : qsTr("Missing"))
                chipTone: !page.checked ? "dim" : (page.ok ? "ok" : "warn")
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
                 : (page.picker !== "" ? qsTr("The window that asks what to share · %1").arg(page.base(page.picker))
                                       : qsTr("The window that asks what to share is not installed"))
            valueText: !page.checked ? "" : (page.picker !== "" ? qsTr("Found") : qsTr("Not found"))
        }

        SetRow {
            icon: "video"
            title: qsTr("Screen capture service")
            sub: !page.checked ? qsTr("Checking…")
                 : (page.portal !== "" ? qsTr("Lets apps capture the screen through the desktop · %1").arg(page.base(page.portal))
                                       : qsTr("The desktop's screen capture service was not found"))
            valueText: !page.checked ? "" : (page.hasCast ? qsTr("Available") : qsTr("Absent"))
        }
    }
}
