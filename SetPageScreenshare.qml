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

SetPage {
    id: page
    property var entry: null

    title: qsTr("Screen Sharing")
    blurb: qsTr("The portal chooser that appears when an app asks to share.")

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
                    page.message = qsTr("Could not read portal status.");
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
                page.message = qsTr("nyxus-share-portal-status exited %1").arg(code);
            }
        }
    }

    SetInstGeneric {
        label: qsTr("Portal")
        status: !page.checked ? qsTr("Checking") : (page.ok ? qsTr("Ready") : qsTr("Missing"))
        level: !page.checked ? -1 : (page.ok ? 0 : 1)
        live: qsTr("xdg-desktop-portal")
        readouts: [
            { label: qsTr("Portal"), value: !page.checked ? "—" : (page.ok ? qsTr("Ready") : qsTr("Missing")), level: page.checked && !page.ok ? 1 : 0 },
            { label: qsTr("Picker"), value: !page.checked ? "—" : (page.picker !== "" ? qsTr("Found") : qsTr("Not found")), level: page.checked && page.picker === "" ? 1 : 0 },
            { label: qsTr("ScreenCast"), value: !page.checked ? "—" : (page.interfaces.indexOf("ScreenCast") >= 0 ? qsTr("Yes") : qsTr("No")), level: page.checked && page.interfaces.indexOf("ScreenCast") < 0 ? 1 : 0 }
        ]
    }

    SetCard {
        heading: qsTr("Chooser")
        tone: page.tone
        note: qsTr("There is no always-open picker here because portals launch their chooser only when an app requests screen or window sharing. On Hyprland, that real chooser is hyprland-share-picker from xdg-desktop-portal-hyprland.")

        SetIceFace {
            kicker: qsTr("PORTAL")
            reading: page.checked ? (page.ok ? qsTr("READY") : qsTr("MISSING")) : qsTr("CHECKING")
            caption: page.message !== "" ? page.message : qsTr("Checking the Hyprland portal and picker")
            selected: page.ok
        }
        SetButton {
            text: qsTr("Check again")
            busy: check.running
            busyText: qsTr("Checking…")
            onClicked: page.refresh()
        }
    }

    SetCard {
        heading: qsTr("What is installed")
        tone: page.tone
        note: qsTr("A sharing request should enter xdg-desktop-portal-hyprland's ScreenCast implementation, then show its chooser. If this card says Missing, the chooser would not appear and apps may fail or fall back.")

        SetIceFace {
            kicker: qsTr("PICKER")
            reading: page.picker !== "" ? qsTr("FOUND") : qsTr("NOT FOUND")
            caption: page.picker !== "" ? page.picker : qsTr("hyprland-share-picker is not on PATH")
            selected: page.picker !== ""
        }
        SetIceFace {
            kicker: qsTr("SCREENCAST")
            reading: page.interfaces.indexOf("ScreenCast") >= 0 ? qsTr("ADVERTISED") : qsTr("ABSENT")
            caption: page.portal !== "" ? page.portal : qsTr("Hyprland portal file was not found")
            selected: page.interfaces.indexOf("ScreenCast") >= 0
        }
    }
}
