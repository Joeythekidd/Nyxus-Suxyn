pragma Singleton
// Nyxus Suxyn — ThermalWatch: one plain notice when the CPU gets hot enough to slow itself down (Q-031, pow-thermal).
//
// Windows and macOS both tell you when the machine is throttling ("your Mac is running hot"); before this the shell
// said nothing and the only sign was a slow machine and a loud fan. The watcher:
//
//   · finds the CPU sensor ONCE from sysfs (k10temp Tctl on AMD, coretemp "Package id 0" on Intel, zenpower Tdie,
//     else the ACPI thermal zone), plus Intel's package throttle counter when the kernel publishes it;
//   · reads that one file every 20 s with a FileView (a sysfs read, no process spawned, no GPU touched);
//   · asks PowerRule.heatStep whether to speak: two hot samples in a row, at most one notice per 30 minutes, and
//     only again after the CPU has really cooled (10 °C under the limit twice);
//   · announces through Bus.announceWith (Quiet / do-not-disturb respected) with a button that opens the System
//     monitor, where the busy apps are.
//
// Off switch: Settings ▸ Power ▸ Heat (power.heat_toast, default on). With it off nothing is read at all.
// fence: NYXUS_THERMAL_TEST=1 enables `qs ipc call thermal testTemp N` (a fake reading); otherwise it refuses.
import Quickshell
import Quickshell.Io
import QtQuick
import "PowerRule.js" as PowerRule

Singleton {
    id: tw

    property bool started: false
    function start(): void { tw.started = true; }

    // what was found
    property string sensor: ""        // k10temp | coretemp | zenpower | acpitz | "" (none)
    property string tempPath: ""
    property string throttlePath: ""
    property real critC: NaN
    readonly property int limitC: PowerRule.heatLimit(tw.sensor, tw.critC)
    readonly property bool active: tw.started && Prefs.heatNotice && tw.tempPath !== ""

    // what was read
    property real tempC: NaN
    property bool hot: false
    property int notices: 0
    property var _st: ({ hot: 0, cool: 0, armed: true, lastMs: 0 })
    property real _throttleLast: -1
    property bool _throttled: false
    readonly property bool testMode: Quickshell.env("NYXUS_THERMAL_TEST") === "1"

    Process {
        id: find
        running: tw.started
        command: ["sh", "-c",
            'best=; bp=; bc=; '
          + 'for h in /sys/class/hwmon/hwmon*; do n=$(cat "$h/name" 2>/dev/null) || continue; '
          + '  case "$n" in k10temp|zenpower|coretemp) ;; acpitz) [ -z "$best" ] || continue ;; *) continue ;; esac; '
          + '  p=; for l in "$h"/temp*_label; do [ -r "$l" ] || continue; case "$(cat "$l")" in Tctl|Tdie|"Package id 0") p=${l%_label}_input; break ;; esac; done; '
          + '  [ -n "$p" ] || p=$h/temp1_input; [ -r "$p" ] || continue; '
          + '  c=$(cat "${p%_input}_crit" 2>/dev/null); best=$n; bp=$p; bc=$c; '
          + '  [ "$n" = acpitz ] || break; '
          + 'done; '
          + 't=/sys/devices/system/cpu/cpu0/thermal_throttle/package_throttle_count; [ -r "$t" ] || t=; '
          + 'echo "$best|$bp|$bc|$t"']
        stdout: StdioCollector {
            onStreamFinished: {
                var f = String(this.text).trim().split("|");
                tw.sensor = f[0] || "";
                tw.tempPath = f[1] || "";
                var c = parseFloat(f[2]);
                tw.critC = isFinite(c) ? c / 1000 : NaN;
                tw.throttlePath = f[3] || "";
            }
        }
    }

    FileView {
        id: tempFile
        path: tw.active ? tw.tempPath : ""
        blockLoading: true
        printErrors: false
        onLoaded: {
            var v = parseFloat(tempFile.text().trim());
            if (isFinite(v))
                tw._sample(v / 1000);
        }
    }
    FileView {
        id: throttleFile
        path: tw.active ? tw.throttlePath : ""
        blockLoading: true
        printErrors: false
        onLoaded: {
            var v = parseFloat(throttleFile.text().trim());
            if (!isFinite(v))
                return;
            tw._throttled = tw._throttleLast >= 0 && v > tw._throttleLast;
            tw._throttleLast = v;
        }
    }

    Timer {
        interval: 20000
        repeat: true
        running: tw.active
        onTriggered: {
            if (tw.throttlePath !== "")
                throttleFile.reload();
            tempFile.reload();
        }
    }

    function _sample(c) {
        tw.tempC = Math.round(c * 10) / 10;
        var st = PowerRule.heatStep(tw._st, tw.tempC, tw.limitC, Date.now(), tw._throttled);
        tw._throttled = false;
        tw.hot = st.hot > 0;
        if (st.notify)
            tw._announce();
        delete st.notify;
        tw._st = st;
    }

    function _announce() {
        tw.notices += 1;
        Bus.announceWith(qsTr("Your computer is running hot"),
                         qsTr("The processor is at %1 °C and is slowing itself down to cool off. Make sure the vents are not covered; the System monitor shows what is keeping it busy.")
                             .arg(Math.round(tw.tempC)),
                         qsTr("Power"), "notification",
                         [{ text: qsTr("Show what is busy"), invoke: function () { Bus.openSysmon(); } }],
                         false, false);
    }

    IpcHandler {
        target: "thermal"
        function state(): string {
            return JSON.stringify({ active: tw.active, sensor: tw.sensor, path: tw.tempPath, limit: tw.limitC,
                                    temp: tw.tempC, hot: tw.hot, notices: tw.notices, armed: tw._st.armed,
                                    throttleCounter: tw.throttlePath !== "" });
        }
        function testTemp(c: real): string {
            if (!tw.testMode) return "refused: test hook off";
            tw._sample(c);
            return "temp=" + tw.tempC + " hot=" + tw.hot + " notices=" + tw.notices;
        }
    }
}
