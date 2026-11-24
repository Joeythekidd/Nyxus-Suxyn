pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Mouse & touchpad.   MODULE 3.
//
// Backend: Hyprland's `input {}` and `input:touchpad {}`, through
// `HyprApply.qml` — every control here writes a key to `settings.json` and the
// applier pushes the whole set with one `hyprctl --batch`. Read that file's
// header for why the truth lives in the store rather than in a conf shard.
//
// Ice stones, not pointer/touchpad/device spreadsheet rows. Speed sliders
// stay sliders, under stones that show the live numbers. The touchpad card
// hides itself when there is no touchpad. Polling rate is read, not written.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Mouse & touchpad")
    blurb: qsTr("How the pointer moves, how it scrolls, and which buttons do what.")

    property var mice: []
    property var touchpads: []
    property bool probed: false
    property string pollText: ""

    readonly property real sens: SettingsStore.numberValue("mouse_sensitivity", 0)
    readonly property string accel: SettingsStore.stringValue("mouse_accel_profile", "adaptive")
    readonly property bool natural: SettingsStore.boolValue("mouse_natural_scroll", false)
    readonly property real scroll: SettingsStore.numberValue("mouse_scroll_factor", 1.0)
    readonly property bool leftHanded: SettingsStore.boolValue("mouse_left_handed", false)
    readonly property bool follow: SettingsStore.numberValue("mouse_follow", 1) !== 0
    readonly property bool tap: SettingsStore.boolValue("touchpad_tap", true)
    readonly property bool tpNatural: SettingsStore.boolValue("touchpad_natural_scroll", true)
    readonly property bool dwt: SettingsStore.boolValue("touchpad_dwt", true)
    readonly property real tpScroll: SettingsStore.numberValue("touchpad_scroll_factor", 1.0)

    readonly property string sensLabel: {
        if (Math.abs(page.sens) < 0.001)
            return "Default";
        return (page.sens > 0 ? "+" : "") + Math.round(page.sens * 100) + "%";
    }

    Process {
        id: devices
        running: false
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                var d;
                try {
                    d = JSON.parse(String(this.text));
                } catch (e) {
                    console.warn("Mouse: hyprctl devices did not return JSON — " + e);
                    page.probed = true;
                    return;
                }
                var m = [], t = [];
                var all = d.mice || [];
                for (var i = 0; i < all.length; ++i) {
                    var name = String(all[i].name || "");
                    // libinput names a trackpad "…touchpad"; a few name it
                    // "…synaptics" or "…trackpad". Anything else is a mouse.
                    if (/touchpad|trackpad|synaptics|glidepoint/i.test(name))
                        t.push(all[i]);
                    else
                        m.push(all[i]);
                }
                page.mice = m;
                page.touchpads = t;
                page.probed = true;
            }
        }
    }

    Component.onCompleted: { devices.running = true; polling.running = true; }

    // ══ POINTER ════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Pointer")
        tone: page.tone
        note: page.probed && page.mice.length === 0
              ? "Hyprland is not reporting a mouse. These still apply — they "
                + "are compositor-wide — but nothing is using them yet."
              : ""

        SetIceFace {
            kicker: qsTr("SPEED")
            reading: page.sensLabel
            caption: qsTr("How far the pointer travels for the same movement of your hand")
            fillPct: (page.sens + 1) / 2 * 100
        }

        SetSlider {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "mouse_sensitivity"
            tone: page.tone
            from: -1; to: 1; snap: 0.05; defaultValue: 0
            format: function (v) {
                if (Math.abs(v) < 0.001) return "Default";
                return (v > 0 ? "+" : "") + Math.round(v * 100) + "%";
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                property string key: "mouse_accel_profile"; property string defaultValue: "adaptive"
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("ADAPTIVE")
                caption: qsTr("Travels further when you move quickly")
                selected: page.accel === "adaptive"
                interactive: true
                onActivated: SettingsStore.setValue("mouse_accel_profile", "adaptive")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("FLAT")
                caption: qsTr("One-to-one, no acceleration")
                selected: page.accel === "flat"
                interactive: true
                onActivated: SettingsStore.setValue("mouse_accel_profile", "flat")
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                property string key: "mouse_natural_scroll"; property bool defaultValue: false
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("STANDARD")
                caption: qsTr("Wheel moves the page")
                selected: !page.natural
                interactive: true
                onActivated: SettingsStore.setValue("mouse_natural_scroll", false)
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("NATURAL")
                caption: qsTr("Content follows your fingers")
                selected: page.natural
                interactive: true
                onActivated: SettingsStore.setValue("mouse_natural_scroll", true)
            }
        }

        SetIceFace {
            kicker: qsTr("SCROLL SPEED")
            reading: page.scroll.toFixed(1) + "×"
            caption: qsTr("Lines moved per notch of the wheel")
            fillPct: Math.min(100, (page.scroll - 0.2) / (4.0 - 0.2) * 100)
        }

        SetSlider {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "mouse_scroll_factor"
            tone: page.tone
            from: 0.2; to: 4.0; snap: 0.1; defaultValue: 1.0
            suffix: "×"
        }

        SetIceFace {
            property string key: "mouse_left_handed"; property bool defaultValue: false
            compact: true
            kicker: qsTr("SWAP BUTTONS")
            reading: page.leftHanded ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Left-handed layout — the right button becomes the primary one")
            selected: page.leftHanded
            interactive: true
            onActivated: SettingsStore.setValue("mouse_left_handed", !page.leftHanded)
        }

        SetIceFace {
            property string key: "mouse_follow"; property int defaultValue: 1
            compact: true
            kicker: qsTr("FOCUS FOLLOWS")
            reading: page.follow ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Windows become active when the pointer moves over them, without a click")
            selected: page.follow
            interactive: true
            onActivated: SettingsStore.setValue("mouse_follow", page.follow ? 0 : 1)
        }
    }

    // ══ TOUCHPAD ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Touchpad")
        tone: page.tone
        visible: page.touchpads.length > 0
        note: page.touchpads.length > 0
              ? "Detected: " + page.touchpads[0].name : ""

        SetIceFace {
            property string key: "touchpad_tap"; property bool defaultValue: true
            compact: true
            kicker: qsTr("TAP TO CLICK")
            reading: page.tap ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("A tap counts as a click, without pressing the pad down")
            selected: page.tap
            interactive: true
            onActivated: SettingsStore.setValue("touchpad_tap", !page.tap)
        }

        SetIceFace {
            property string key: "touchpad_natural_scroll"; property bool defaultValue: true
            compact: true
            kicker: qsTr("TWO-FINGER")
            reading: page.tpNatural ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Natural direction — content follows your fingers")
            selected: page.tpNatural
            interactive: true
            onActivated: SettingsStore.setValue("touchpad_natural_scroll", !page.tpNatural)
        }

        SetIceFace {
            property string key: "touchpad_dwt"; property bool defaultValue: true
            compact: true
            kicker: qsTr("IGNORE WHILE TYPING")
            reading: page.dwt ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Stops the cursor jumping when your palm brushes the pad mid-sentence")
            selected: page.dwt
            interactive: true
            onActivated: SettingsStore.setValue("touchpad_dwt", !page.dwt)
        }

        SetIceFace {
            kicker: qsTr("PAD SCROLL")
            reading: page.tpScroll.toFixed(1) + "×"
            caption: qsTr("Touchpad scroll speed")
            fillPct: Math.min(100, (page.tpScroll - 0.2) / (3.0 - 0.2) * 100)
        }

        SetSlider {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "touchpad_scroll_factor"
            tone: page.tone
            from: 0.2; to: 3.0; snap: 0.1; defaultValue: 1.0
            suffix: "×"
        }
    }

    // ══ WHAT IS ATTACHED ═══════════════════════════════════════════════
    SetCard {
        heading: qsTr("Attached devices")
        tone: page.tone

        SetIceFace {
            visible: page.probed && page.mice.length === 0 && page.touchpads.length === 0
            compact: true
            kicker: qsTr("POINTER")
            caption: qsTr("No pointing device reported")
            detail: qsTr("Hyprland lists nothing under mice. If you are using one right now, ")
                    + "it is attached but not named — which is harmless."
        }

        Repeater {
            model: page.mice.concat(page.touchpads)
            delegate: SetIceFace {
                required property var modelData
                compact: true
                kicker: /touchpad|trackpad|synaptics|glidepoint/i.test(String(modelData.name || ""))
                        ? "TOUCHPAD" : "MOUSE"
                caption: String(modelData.name || qsTr("Pointing device"))
                detail: modelData.defaultSpeed !== undefined
                        ? "libinput default speed " + modelData.defaultSpeed : ""
            }
        }

        // The directive asks for polling rate. It is genuinely readable — the
        // USB HID descriptor's bInterval, which is what `usbhid` uses — but it
        // is a property of the DEVICE's firmware, not a compositor setting:
        // there is no Wayland, libinput or Hyprland call that changes it, and
        // the kernel's `usbhid.mousepoll` is a boot parameter. Showing it as a
        // slider would be a control that does nothing, which is worse than a
        // number that is true.
        SetIceFace {
            kicker: qsTr("POLLING")
            reading: page.pollText === "" ? "—" : page.pollText.replace(/ Hz/g, "").split(" · ")[0]
            caption: page.pollText !== ""
                     ? page.pollText
                     : "No USB pointing device is reporting an interval"
            detail: page.pollText !== ""
                    ? "Reported by the device's USB descriptor. Set in the mouse's own firmware — no desktop setting changes it."
                    : ""
        }
    }

    // bInterval is the poll interval in milliseconds; 1 ms is 1000 Hz. Read
    // from the USB device tree for interfaces the HID driver has claimed as a
    // mouse. Guarded end to end so a machine with no USB mouse — or no
    // /sys/bus/usb at all, in a VM — produces an empty string and not an error.
    Process {
        id: polling
        running: false
        command: ["sh", "-c",
            'out=""; '
          + 'for d in /sys/bus/usb/drivers/usbhid/*/; do '
          + '  [ -e "$d/bInterval" ] || continue; '
          + '  proto=$(cat "$d/bInterfaceProtocol" 2>/dev/null); '
          + '  [ "$proto" = "02" ] || continue; '
          + '  iv=$(cat "$d/bInterval" 2>/dev/null); '
          + '  case "$iv" in ""|*[!0-9]*) continue;; esac; '
          + '  [ "$iv" -gt 0 ] || continue; '
          + '  hz=$((1000 / iv)); '
          + '  out="${out}${hz} Hz "; '
          + 'done; '
          + 'printf "%s" "$out"']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                page.pollText = t === "" ? "" : t.split(/\s+Hz\s*/).filter(function (x) {
                    return x !== "";
                }).map(function (x) { return x + " Hz"; }).join(" · ");
            }
        }
    }
}
