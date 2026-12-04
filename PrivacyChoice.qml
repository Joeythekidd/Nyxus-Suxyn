// Nyxus Suxyn — PrivacyChoice (Q-014, 2026-12-04).
//
// One privacy switch that CHANGES what the computer does, and reports what it is doing now. Used by the
// first-run Welcome and by Settings > Privacy so both show, and set, the same thing.
//
//   kind "crash"    the crash-report watcher. The truth is the flag file ~/.config/nyxus/crashd.disabled
//                   (recovery-io.py crash-reports status|on|off); absent = reports are kept.
//   kind "weather"  Weather's automatic location. The same choice as Settings > Weather "Use my location":
//                   weather.json `here_on` (the established key) and settings.json `weather_auto_location`
//                   (the alias the first-run page wrote); weather-io.py reads both, off = no lookup at all.
//   kind "phone"    Phone link (KDE Connect): settings.json `phone_link_enabled`; `nyxus-phone-link on|off`
//                   starts / stops kdeconnectd + its indicator.
//
// `sub` is the live one-line state for the row; `busy` / `failed` raise the switch's status pip.
import Quickshell
import Quickshell.Io
import QtQuick

Item {
    id: pc

    property string kind: "crash"
    property real tone: 0.35
    property bool state: false            // what is true right now (read back, not what was asked)
    property bool known: false
    property bool busy: false
    property bool failed: false
    property string note: ""              // why the last change did not work
    property string place: ""             // weather: the town it found, when it has one
    property bool want: false             // what the last flip asked for (settings.json is saved a moment later, so a read-back right after a flip would be stale)

    property bool daemon: false           // phone: is kdeconnectd actually running right now
    readonly property string sub: pc.failed && pc.note !== "" ? pc.note
        : pc.kind === "crash"
            ? (pc.state ? qsTr("On: reports are kept on this computer only, never sent")
                        : qsTr("Off: no new Nyxus reports; the system keeps its own crash dumps"))
        : pc.kind === "weather"
            ? (pc.state ? qsTr("On: Weather checks where you are at start, every 30 min, on Wi-Fi change")
                        : qsTr("Off: Weather never looks up your place; you type a city"))
        : pc.state ? (pc.daemon ? qsTr("On: phones on this network can find this computer; you approve each")
                                : qsTr("On, but KDE Connect is not running yet; it starts at your next sign-in"))
                   : (pc.daemon ? qsTr("Off, but KDE Connect is still running until you sign out")
                                : qsTr("Off: KDE Connect is not running and nothing listens for phones"))

    implicitWidth: sw.implicitWidth
    implicitHeight: sw.implicitHeight

    function reread() {
        if (pc.kind === "crash") readCrash.running = true;
        else if (pc.kind === "weather") readWeather.running = true;
        else readPhone.running = true;
    }
    Component.onCompleted: pc.reread()

    function _fail(msg) { pc.busy = false; pc.failed = true; pc.note = msg; pc.reread(); }

    function change(v) {
        if (pc.busy) return;
        pc.busy = true; pc.failed = false; pc.note = ""; pc.want = v;
        if (pc.kind === "crash") {
            setCrash.command = ["python3", Quickshell.shellPath("recovery-io.py"), "crash-reports", v ? "on" : "off"];
            setCrash.running = true;
        } else if (pc.kind === "weather") {
            SettingsStore.setValue("weather_auto_location", v);      // written FIRST: weather-io reads it
            setWeather.command = ["python3", Quickshell.shellPath("weather-io.py"), "here", v ? "allow" : "off", "--no-alerts"];
            setWeather.running = true;
        } else {
            SettingsStore.setValue("phone_link_enabled", v);
            setPhone.command = ["nyxus-phone-link", v ? "on" : "off"];
            setPhone.running = true;
        }
    }

    SetSwitch {
        id: sw
        anchors.fill: parent
        checked: pc.state
        pending: pc.busy
        failed: pc.failed
        tone: pc.tone
        onToggled: function (v) { pc.change(v); }
    }

    Process {
        id: readCrash
        command: ["python3", Quickshell.shellPath("recovery-io.py"), "crash-reports", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { var j = JSON.parse(String(this.text)); pc.state = j.on === true; pc.known = true; } catch (e) { }
            }
        }
    }
    Process {
        id: setCrash
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    pc.state = j.on === true; pc.known = true; pc.busy = false;
                    if (j.ok === false) { pc.failed = true; pc.note = j.error || qsTr("Could not change crash reports."); }
                    else if (j.note) { pc.failed = true; pc.note = qsTr("Switched on, but the crash watcher did not start: %1").arg(String(j.note).split("\n")[0].slice(0, 48)); }
                } catch (e) { pc._fail(qsTr("Could not change crash reports.")); }
            }
        }
    }
    function _weatherApply(txt, fromSet) {
        try {
            var j = JSON.parse(txt), h = j.here || ({});
            pc.state = fromSet ? (j.ok === false ? pc.state : pc.want) : (h.allowed === true ? h.on !== false : h.on === true);
            pc.place = (h.name || "") + (h.admin ? ", " + h.admin : "");
            pc.known = true;
            if (fromSet) { pc.busy = false; if (j.ok === false) { pc.failed = true; pc.note = j.error || qsTr("Could not change this."); } }
        } catch (e) { if (fromSet) pc._fail(qsTr("Could not change this.")); }
    }
    Process {
        id: readWeather
        command: ["python3", Quickshell.shellPath("weather-io.py"), "here", "status"]
        stdout: StdioCollector { onStreamFinished: pc._weatherApply(String(this.text), false) }
    }
    Process {
        id: setWeather
        stdout: StdioCollector { onStreamFinished: pc._weatherApply(String(this.text), true) }
    }
    Process {
        id: readPhone
        command: ["nyxus-phone-link", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { var j = JSON.parse(String(this.text)); pc.state = j.enabled === true; pc.daemon = j.daemon === true; pc.known = true; } catch (e) { }
            }
        }
    }
    Process {
        id: setPhone
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    pc.state = pc.want; pc.daemon = j.daemon === true; pc.known = true; pc.busy = false;
                } catch (e) { pc._fail(qsTr("The phone-link helper is not installed yet.")); }
            }
        }
    }
}
