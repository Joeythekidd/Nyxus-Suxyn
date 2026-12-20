pragma ComponentBehavior: Bound
// Settings ▸ Apps ▸ System Monitor.
import QtQuick

SetPage {
    id: page
    property var entry: null

    // Sysmon stores the graph span as 60 / 300 / 3600 s; an older stored 30..600 shows as the nearest choice up
    readonly property int spanValue: {
        var v = SettingsStore.numberValue("app_mon_graph_span", 60);
        return v <= 60 ? 60 : v <= 300 ? 300 : 3600;
    }
    readonly property string spanLabel: page.spanValue === 60 ? qsTr("1 min") : page.spanValue === 300 ? qsTr("5 min") : qsTr("1 h")

    title: qsTr("System Monitor")
    blurb: qsTr("How System Monitor checks this computer.")

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "pulse"
        heroTitle: Sys.cpuPercent >= 90 ? qsTr("Very busy") : Sys.cpuPercent >= 50 ? qsTr("Busy") : qsTr("Taking it easy")
        heroSub: qsTr("Live from this computer; below is how System Monitor draws it")
        heroReads: [
            { label: qsTr("Processor"), value: String(Sys.cpuPercent), unit: "%", spark: Sys.histCpu, sparkMax: 100, hot: ringHot, hotText: qsTr("FULL"), note: qsTr("this last minute") },
            { label: qsTr("Memory"), value: String(Sys.memPercent), unit: "%", spark: Sys.histMem, sparkMax: 100, note: qsTr("this last minute") },
            { label: qsTr("Looks every"), value: String(SettingsStore.value("app_mon_refresh_secs", 2)), unit: "s", note: qsTr("keeps %1").arg(page.spanLabel) } ]
        label: qsTr("Sampling")
        icon: "gauge"
        // how often it samples is a setting, shown in a neutral chip (batch 5: a green OK chip)
        status: qsTr("Every %1 s").arg(SettingsStore.value("app_mon_refresh_secs", 2))
        level: -1
        live: qsTr("System Monitor")
        // live: CPU load now (ring) and the shell's own 36-sample history (spark)
        ringFrac: Sys.cpuPercent / 100
        ringHot: Sys.cpuPercent >= 90
        ringValue: String(Sys.cpuPercent)
        ringUnit: qsTr("% CPU")
        spark: Sys.histCpu
        readouts: [
            { label: qsTr("Refresh"), value: String(SettingsStore.value("app_mon_refresh_secs", 2)), unit: "s" },
            { label: qsTr("History"), value: page.spanLabel },
            { label: qsTr("Per core"), value: SettingsStore.value("app_mon_per_core", true) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Network"), value: String(SettingsStore.value("app_mon_net_unit", "byte/s")) === "bit/s" ? qsTr("Bits/s") : qsTr("Bytes/s") }
        ]
    }

    SetCard {
        heading: qsTr("Sampling")
        tone: page.tone
        SetRow {
            icon: "clock"
            title: qsTr("Refresh every")
            sub: qsTr("How often the numbers update")
            SetSlider {
                key: "app_mon_refresh_secs"
                defaultValue: 2
                from: 1; to: 30; snap: 1
                suffix: " s"
            }
        }
        SetRow {
            icon: "log"
            title: qsTr("Graph history")
            sub: qsTr("How far back the graphs reach")
            SetChoice {
                key: "app_mon_graph_span"
                defaultValue: 60
                value: page.spanValue
                options: [{ value: 60, label: qsTr("1 min") }, { value: 300, label: qsTr("5 min") }, { value: 3600, label: qsTr("1 h") }]
            }
        }
        SetRow {
            icon: "chip"
            title: qsTr("Show every CPU core")
            sub: qsTr("One bar per core instead of a single total")
            SetSwitch { key: "app_mon_per_core"; defaultValue: true }
        }
        SetRow {
            icon: "net"
            title: qsTr("Network speed in")
            sub: qsTr("Bytes or bits per second")
            // the stored values stay "byte/s" / "bit/s" (System Monitor reads them); the labels are words
            SetChoice {
                key: "app_mon_net_unit"
                defaultValue: "byte/s"
                options: [{ value: "byte/s", label: qsTr("Bytes/s") }, { value: "bit/s", label: qsTr("Bits/s") }]
            }
        }
    }

    SetCard {
        heading: qsTr("Alerts")
        tone: page.tone
        SetRow {
            icon: "chip"
            title: qsTr("Processor busy")
            sub: qsTr("Alert when total CPU use stays above this")
            SetSlider {
                key: "app_mon_cpu_alert"
                defaultValue: 90
                from: 50; to: 100; snap: 5
                suffix: "%"
            }
        }
        SetRow {
            icon: "layers"
            title: qsTr("Memory in use")
            sub: qsTr("Alert above this share of memory")
            SetSlider {
                key: "app_mon_mem_alert"
                defaultValue: 85
                from: 50; to: 99; snap: 5
                suffix: "%"
            }
        }
        SetRow {
            icon: "layers"
            title: qsTr("Swap in use")
            sub: qsTr("Alert above this share of swap")
            SetSlider {
                key: "app_mon_swap_alert"
                defaultValue: 50
                from: 10; to: 100; snap: 10
                suffix: "%"
            }
        }
        SetRow {
            icon: "disk"
            title: qsTr("Disk full")
            sub: qsTr("Any mounted filesystem")
            SetSlider {
                key: "app_mon_disk_alert"
                defaultValue: 90
                from: 50; to: 99; snap: 1
                suffix: "%"
            }
        }
        SetRow {
            icon: "temp"
            title: qsTr("Temperature")
            sub: qsTr("Hottest sensor")
            SetSlider {
                key: "app_mon_temp_alert"
                defaultValue: 85
                from: 50; to: 105; snap: 5
                suffix: " °C"
            }
        }
        SetRow {
            icon: "battery"
            title: qsTr("Battery low")
            sub: qsTr("While discharging")
            SetSlider {
                key: "app_mon_batt_alert"
                defaultValue: 15
                from: 5; to: 50; snap: 5
                suffix: "%"
            }
        }
        SetRow {
            icon: "clock"
            title: qsTr("Hold for")
            sub: qsTr("How long a reading must stay past its limit before it counts")
            SetSlider {
                key: "app_mon_alert_hold"
                defaultValue: 10
                from: 0; to: 120; snap: 5
                suffix: " s"
            }
        }
        SetRow {
            icon: "bell"
            title: qsTr("Desktop notification")
            sub: qsTr("Also notify when an alert fires, while System Monitor is open")
            SetSwitch { key: "app_mon_alert_notify"; defaultValue: false }
        }
    }

    SetCard {
        heading: qsTr("Opening")
        tone: page.tone
        SetRow {
            icon: "gauge"
            title: qsTr("Open on")
            sub: qsTr("Which tab System Monitor starts on")
            SetChoice {
                key: "app_mon_default_tab"
                defaultValue: "Overview"
                options: [{ value: "Overview", label: qsTr("Overview") }, { value: "Processes", label: qsTr("Processes") }, { value: "CPU", label: qsTr("CPU") }, { value: "Memory", label: qsTr("Memory") }, { value: "Storage", label: qsTr("Storage") }, { value: "Network", label: qsTr("Network") }, { value: "GPU", label: qsTr("GPU") }, { value: "Thermal", label: qsTr("Thermal") }, { value: "Power", label: qsTr("Power") }, { value: "Startup", label: qsTr("Startup") }, { value: "Services", label: qsTr("Services") }]
            }
        }
    }

    SetResetRow {
        what: qsTr("System Monitor")
        keys: ["app_mon_refresh_secs", "app_mon_graph_span",
               "app_mon_per_core", "app_mon_net_unit",
               "app_mon_cpu_alert", "app_mon_mem_alert", "app_mon_swap_alert", "app_mon_disk_alert",
               "app_mon_temp_alert", "app_mon_batt_alert", "app_mon_alert_hold", "app_mon_alert_notify",
               "app_mon_default_tab"]
    }
}
