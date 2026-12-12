pragma Singleton
// Nyxus Suxyn — PowerUsage: the five-minute sampler behind Settings ▸ Power ▸ Battery usage (Q-031, pow-app-usage).
//
// Every 5 minutes it runs `power-usage-io.py sample` once (one short python process: it reads /proc/<pid>/stat and
// the battery's power_now, writes one line under ~/.local/state/nyxus/power-usage/, and exits). Nothing else: the
// report and the "what keeps it awake" list are computed only while the Power page is open. No GPU is touched and
// nvidia-smi is never run. While the screen is off nobody is reading this, but the machine is still using power,
// so the sampler keeps going — that is exactly the time a battery page has to account for.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: pu

    property bool started: false
    property string lastResult: ""
    readonly property string script: Quickshell.shellPath("power-usage-io.py")

    function start(): void {
        if (pu.started) return;
        pu.started = true;
        sampler.running = true;          // the baseline, so the first real interval lands 5 min after login
    }

    Process {
        id: sampler
        running: false
        command: ["python3", "-I", pu.script, "sample"]
        stdout: StdioCollector { onStreamFinished: pu.lastResult = String(this.text).trim() }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") console.warn("PowerUsage: " + m.split("\n").pop());
            }
        }
    }
    Timer {
        interval: 300000
        repeat: true
        running: pu.started
        onTriggered: if (!sampler.running) sampler.running = true
    }

    IpcHandler {
        target: "powerusage"
        function state(): string { return JSON.stringify({ started: pu.started, last: pu.lastResult }); }
        function sample(): string { if (!sampler.running) sampler.running = true; return "sampling"; }
    }
}
