pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Monitor.
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Monitor")
    blurb: qsTr("How System Monitor checks this computer.")

    SetInstGeneric {
        label: qsTr("Sampling")
        status: qsTr("Every %1 s").arg(SettingsStore.value("app_mon_refresh_secs", 2))
        level: 0
        live: qsTr("System Monitor")
        // live: CPU load now (ring) and the shell's own 36-sample history (spark)
        ringFrac: Sys.cpuPercent / 100
        ringHot: Sys.cpuPercent >= 90
        ringValue: String(Sys.cpuPercent)
        ringUnit: qsTr("% CPU")
        spark: Sys.histCpu
        readouts: [
            { label: qsTr("Refresh"), value: String(SettingsStore.value("app_mon_refresh_secs", 2)), unit: "s" },
            { label: qsTr("History"), value: String(SettingsStore.value("app_mon_graph_span", 60)), unit: "s" },
            { label: qsTr("Per core"), value: SettingsStore.value("app_mon_per_core", true) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Network"), value: String(SettingsStore.value("app_mon_net_unit", "byte/s")) }
        ]
    }

    SetCard {
        heading: qsTr("Sampling")
        tone: page.tone
        SetRow {
            title: qsTr("Refresh every")
            sub: qsTr("How often the numbers update, in seconds")
            SetSlider {
                key: "app_mon_refresh_secs"
                defaultValue: 2
                from: 1; to: 30; snap: 1
            }
        }
        SetRow {
            title: qsTr("Graph history")
            sub: qsTr("How far back the graphs reach, in seconds")
            SetSlider {
                key: "app_mon_graph_span"
                defaultValue: 60
                from: 30; to: 600; snap: 30
            }
        }
        SetRow {
            title: qsTr("Show every CPU core")
            sub: qsTr("One bar per core instead of a single total")
            SetSwitch { key: "app_mon_per_core"; defaultValue: true }
        }
        SetRow {
            title: qsTr("Network speed in")
            sub: qsTr("Bytes or bits per second")
            SetChoice {
                key: "app_mon_net_unit"
                defaultValue: "byte/s"
                options: ["byte/s", "bit/s"]
            }
        }
    }

    SetResetRow {
        what: qsTr("Monitor")
        keys: ["app_mon_refresh_secs", "app_mon_graph_span",
               "app_mon_per_core", "app_mon_net_unit"]
    }
}
