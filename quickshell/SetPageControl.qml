pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Hardware app (the window, not This machine's hardware).
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Hardware app")
    blurb: qsTr("How the Hardware window checks this computer.")

    ownStage: true

    // ══ THE THERMAL RAIL (T-0144): what the page opens on ════════════════════════════════════════
    // One rail from 30 to 110 degrees. On it: where the processor is now (the knob), how far it has swung in the last
    // minute (the lit run, from Sys.histTemp), and the limit this page sets (the warm notch; past it the rail is warm).
    // Drag "Warn above" below and the notch moves; pick Fahrenheit and the figures follow. A computer that reports no
    // temperature has the rail and the notch and no knob: nothing is made up.
    readonly property int warnC: Math.round(SettingsStore.numberValue("app_hw_warn_temp", 85))
    readonly property int pollSecs: Math.round(SettingsStore.numberValue("app_hw_poll_secs", 2))
    readonly property bool fahrenheit: SettingsStore.stringValue("app_hw_temp_unit", "Celsius") === "Fahrenheit"
    readonly property string unit: page.fahrenheit ? "°F" : "°C"
    readonly property bool hasTemp: Sys.cpuTempC > 0
    readonly property bool hot: page.hasTemp && Sys.cpuTempC >= page.warnC
    readonly property int railLo: 30
    readonly property int railHi: 110
    function railAt(c) { return Math.max(0, Math.min(1, (c - page.railLo) / (page.railHi - page.railLo))); }
    function deg(c) { return page.fahrenheit ? Math.round(c * 9 / 5 + 32) : Math.round(c); }
    // the coolest and the hottest reading of the last minute, or null when there is none
    readonly property var swing: {
        const h = Sys.histTemp || [];
        let lo = Infinity, hi = -Infinity;
        for (let i = 0; i < h.length; i++) {
            const v = Number(h[i]);
            if (v > 0) { lo = Math.min(lo, v); hi = Math.max(hi, v); }
        }
        return isFinite(lo) ? { lo: lo, hi: hi } : null;
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Hardware")
            tone: page.hot ? "warn" : page.hasTemp ? "ok" : "dim"
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s8
                SetHero.Figure {
                    Layout.alignment: Qt.AlignVCenter
                    value: page.hasTemp ? String(page.deg(Sys.cpuTempC)) : ""
                    unit: page.unit
                    caption: qsTr("Processor")
                    hot: page.hot
                }
                SetHero.Words {
                    Layout.alignment: Qt.AlignVCenter
                    tone: stage.tone
                    title: page.hasTemp ? (page.hot ? qsTr("Running hot") : Sys.cpuTempC >= 70 ? qsTr("Working warm") : qsTr("Running cool")) : qsTr("No temperature reported")
                    sub: qsTr("What the Hardware app watches, and when it warns you")
                }
            }
            // the rail
            Item {
                id: rail
                Layout.fillWidth: true
                implicitHeight: Theme.s12
                Accessible.ignored: true
                readonly property real warnX: Math.round(page.railAt(page.warnC) * rail.width)
                readonly property real nowX: Math.round(page.railAt(Sys.cpuTempC) * rail.width)
                Rectangle { y: Theme.s5; width: rail.width; height: Theme.s2; radius: Theme.s1; color: Theme.mbA(0.10) }
                // past the limit the rail is warm
                Rectangle {
                    x: rail.warnX; y: Theme.s5
                    width: Math.max(0, rail.width - rail.warnX); height: Theme.s2; radius: Theme.s1
                    color: Theme.soften(Theme.swaWarnMi, 0.42)
                    Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
                }
                // this last minute: from its coolest reading to its hottest
                Rectangle {
                    visible: page.swing !== null
                    x: page.swing ? Math.round(page.railAt(page.swing.lo) * rail.width) : 0
                    y: Theme.s5
                    width: page.swing ? Math.max(Theme.s2, Math.round((page.railAt(page.swing.hi) - page.railAt(page.swing.lo)) * rail.width)) : 0
                    height: Theme.s2; radius: Theme.s1
                    color: Theme.mbA(0.55)
                }
                // the limit
                Rectangle {
                    x: rail.warnX - 1; y: Theme.s2
                    width: 2; height: Theme.s7; radius: 1
                    color: Theme.swaWarnMi
                    Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
                }
                // now
                Rectangle {
                    visible: page.hasTemp
                    x: rail.nowX - width / 2; y: Theme.s5 + Theme.s1 - height / 2
                    width: Theme.s6; height: Theme.s6; radius: Theme.s4
                    color: Theme.soften(stage.light, 0.22)
                    Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
                    Rectangle { anchors.centerIn: parent; width: Theme.s4; height: Theme.s4; radius: Theme.s2; color: Theme.swaW }
                }
                // the scale: a tick every ten degrees, a figure every twenty
                Repeater {
                    model: 9
                    delegate: Item {
                        id: tick
                        required property int index
                        readonly property int c: page.railLo + tick.index * 10
                        x: Math.round(page.railAt(tick.c) * (rail.width - 1))
                        y: Theme.s8
                        Rectangle { width: 1; height: tick.index % 2 === 1 ? Theme.s3 : Theme.s2; color: Theme.soften(Theme.swaPlumLit, 0.5) }
                        SetHero.Tag {
                            visible: tick.index % 2 === 1
                            x: -Math.round(width / 2); y: Theme.s4
                            text: page.deg(tick.c) + "°"
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                Flow {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    SetHero.Pill { label: qsTr("Warns above"); value: page.deg(page.warnC) + " " + page.unit; tone: "warn"; go: function () { page.reveal(monitoringCard); } }
                    SetHero.Pill { visible: page.hasTemp && !page.hot; value: qsTr("%1 degrees to go").arg(Math.max(0, page.deg(page.warnC) - page.deg(Sys.cpuTempC))) }
                    // T-0244: the lit run is the HOTTEST SENSOR's record, which can sit away from
                    // the processor knob — said in words instead of leaving the two to disagree
                    SetHero.Pill { visible: page.swing !== null; label: qsTr("Hottest sensor"); value: page.swing ? qsTr("%1–%2° this last minute").arg(page.deg(page.swing.lo)).arg(page.deg(page.swing.hi)) : "" }
                    SetHero.Pill { label: qsTr("Checks every"); value: page.pollSecs + " s"; go: function () { page.reveal(monitoringCard); } }
                }
                // the app itself, in its own colour
                SetHero.Mark { Layout.alignment: Qt.AlignVCenter; Layout.rightMargin: Theme.s3; icon: "nyxus-control"; name: qsTr("Hardware") }
                SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Open Hardware"); icon: "chip"; primary: true; onClicked: Bus.openHardware() }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Hardware")
        icon: "chip"
        // how often it checks is a setting, shown in a neutral chip (batch 5: a green OK chip)
        status: qsTr("Every %1 s").arg(SettingsStore.value("app_hw_poll_secs", 2))
        level: -1
        live: qsTr("this computer")
        // live: CPU package temperature against the warn threshold (ring), its recent history (spark)
        ringFrac: Sys.cpuTempC > 0 ? Math.min(1, Sys.cpuTempC / Math.max(1, Number(SettingsStore.value("app_hw_warn_temp", 85)))) : -1
        ringHot: Sys.cpuTempC > 0 && Sys.cpuTempC >= Number(SettingsStore.value("app_hw_warn_temp", 85))
        ringValue: Sys.cpuTempC > 0 ? String(Sys.cpuTempC) : ""
        ringUnit: qsTr("°C CPU")
        spark: Sys.histTemp
        readouts: [
            { label: qsTr("Check"), value: String(SettingsStore.value("app_hw_poll_secs", 2)), unit: "s" },
            { label: qsTr("Warn above"), value: String(SettingsStore.value("app_hw_warn_temp", 85)), unit: "°" },
            { label: qsTr("Unit"), value: SettingsStore.value("app_hw_temp_unit", "Celsius") === "Fahrenheit" ? "°F" : "°C" },
            { label: qsTr("Opens on"), value: String(SettingsStore.value("app_hw_default_tab", "Overview")) }
        ]
    }

    SetCard {
        id: monitoringCard
        heading: qsTr("Monitoring")
        tone: page.tone
        SetRow {
            icon: "clock"
            title: qsTr("Check every")
            sub: qsTr("How often the readings refresh")
            SetSlider {
                key: "app_hw_poll_secs"
                defaultValue: 2
                from: 1; to: 60; snap: 1
                suffix: " s"
            }
        }
        SetRow {
            icon: "temp"
            title: qsTr("Temperature unit")
            sub: qsTr("Show temperatures in Celsius or Fahrenheit")
            SetChoice {
                key: "app_hw_temp_unit"
                defaultValue: "Celsius"
                options: ["Celsius", "Fahrenheit"]
            }
        }
        SetRow {
            icon: "warn"
            title: qsTr("Warn above")
            sub: qsTr("The CPU temperature at which its reading turns hot")
            SetSlider {
                key: "app_hw_warn_temp"
                defaultValue: 85
                from: 50; to: 110; snap: 1
                suffix: " °C"
            }
        }
        SetRow {
            icon: "win"
            title: qsTr("Open on")
            sub: qsTr("Which tab the Hardware window starts on")
            SetChoice {
                key: "app_hw_default_tab"
                defaultValue: "Overview"
                options: ["Overview", "Fans", { value: "Thermal", label: qsTr("Sensors") }, "Profiles",
                          "RGB", "Power", "Processes"]
            }
        }
    }

    // ══ WHAT IT WATCHES (T-0244): the page ended after one settings card. What the window
    // will actually find on this machine, from the probe the Hardware page already runs. ══
    readonly property bool capsFailed: !HardwareCaps.probed && HardwareCaps.lastError !== ""
    SetCard {
        heading: qsTr("What it watches on this computer")
        tone: page.tone
        note: HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing, so the window will open with little to show.")
            : page.capsFailed ? qsTr("The hardware probe failed, so what the window will find is unknown.")
            : ""

        SetRow {
            icon: "temp"
            title: qsTr("Temperature sensors")
            sub: page.capsFailed ? qsTr("Could not be counted") : !HardwareCaps.probed ? qsTr("Counting…")
               : HardwareCaps.temps.length === 0 ? qsTr("None reported · the Sensors tab will say so")
               : qsTr("On the Sensors tab, each with its own reading")
            valueText: !HardwareCaps.probed ? "—" : String(HardwareCaps.temps.length)
        }
        SetRow {
            icon: "fan"
            title: qsTr("Fans")
            sub: page.capsFailed ? qsTr("Could not be counted") : !HardwareCaps.probed ? qsTr("Counting…")
               : HardwareCaps.fans.length === 0 ? qsTr("No tachometer reported")
               : qsTr("With their speeds, on the Fans tab")
            valueText: !HardwareCaps.probed ? "—" : String(HardwareCaps.fans.length)
        }
        SetRow {
            icon: "battery"
            title: qsTr("Batteries")
            sub: page.capsFailed ? qsTr("Could not be counted") : !HardwareCaps.probed ? qsTr("Counting…")
               : HardwareCaps.batteries.length === 0 ? qsTr("None · a desktop machine")
               : qsTr("Charge and health, on the Power tab")
            valueText: !HardwareCaps.probed ? "—" : String(HardwareCaps.batteries.length)
        }
        SetRow {
            icon: "chip"
            title: qsTr("This machine's hardware")
            sub: qsTr("The parts themselves · screen light, performance mode, fans")
            navigates: true
            onActivated: Bus.openSettings("hardware")
        }
    }

    SetResetRow {
        what: qsTr("Hardware")
        keys: ["app_hw_poll_secs", "app_hw_temp_unit",
               "app_hw_warn_temp", "app_hw_default_tab"]
    }
}
