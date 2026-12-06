pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Mouse & touchpad.   MODULE 3.
//
// Backend: Hyprland's `input {}` and `input:touchpad {}`, through
// `HyprApply.qml` — every control here writes a key to `settings.json` and the
// applier pushes the whole set with one `hyprctl --batch`. Read that file's
// header for why the truth lives in the store rather than in a conf shard.
//
// One row per setting. Speed sliders stay sliders. The touchpad card hides
// itself when there is no touchpad. Polling rate is read, not written.
import Quickshell
import Quickshell.Io
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Mouse & touchpad")
    blurb: qsTr("How the pointer moves, how it scrolls, and which buttons do what.")

    property var mice: []
    property var touchpads: []
    property bool probed: false
    property bool listFailed: false
    property string pollText: ""

    // Q-023: the gestures the compositor is configured with, read from its own config
    // (never written here). [{ fingers, dir, action }]
    property var gestures: []
    property bool gesturesProbed: false
    function gestureText(g) {
        var f = g.fingers === 1 ? qsTr("One finger") : (g.fingers === 2 ? qsTr("Two fingers") : (g.fingers === 3 ? qsTr("Three fingers") : (g.fingers === 4 ? qsTr("Four fingers") : qsTr("%1 fingers").arg(g.fingers))));
        var d = { horizontal: qsTr("swipe left or right"), vertical: qsTr("swipe up or down"),
                  left: qsTr("swipe left"), right: qsTr("swipe right"), up: qsTr("swipe up"), down: qsTr("swipe down"),
                  pinch: qsTr("pinch"), pinchin: qsTr("pinch in"), pinchout: qsTr("pinch out") };
        return f + " " + (d[g.dir] || g.dir);
    }
    function gestureDoes(g) {
        var a = String(g.action);
        if (a === "workspace") return qsTr("Glide between workspaces");
        if (a === "fullscreen") return qsTr("Full screen");
        if (a === "close") return qsTr("Close the window");
        if (a === "float") return qsTr("Float or tile the window");
        return a;
    }
    Process {
        id: gestureProbe
        running: false
        command: ["sh", "-c",
            'for f in "$HOME/.config/hypr/hyprland.conf" "$HOME"/.config/hypr/conf.d/*.conf; do '
          + '[ -r "$f" ] && grep -hE "^[[:space:]]*gesture[[:space:]]*=" "$f"; done; true']
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [], ls = String(this.text).split("\n");
                for (var i = 0; i < ls.length; ++i) {
                    var m = /gesture\s*=\s*([0-9]+)\s*,\s*([a-z]+)\s*,\s*([a-z]+)/.exec(ls[i]);
                    if (m) out.push({ fingers: Number(m[1]), dir: m[2], action: m[3] });
                }
                page.gestures = out;
                page.gesturesProbed = true;
            }
        }
    }

    readonly property bool follow: SettingsStore.numberValue("mouse_follow", 2) === 1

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
                    page.listFailed = true;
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
                page.listFailed = false;
                page.mice = m;
                page.touchpads = t;
                page.probed = true;
            }
        }
        // A failed read is said ONCE, in the summary row (caption and "Not readable" chip). It was also
        // an amber line floating above the first section (SetPage's failNotes), outside every row.
        onExited: function (code) {
            if (code !== 0) {
                page.listFailed = true;
                page.probed = true;
            }
        }
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        devices.running = true;
        polling.running = true;
    }

    Component.onCompleted: { devices.running = true; polling.running = true; gestureProbe.running = true; }

    SetInstGeneric {
        label: qsTr("Pointer")
        icon: "mouse"
        subtitle: page.listFailed ? qsTr("The list of mice and touchpads could not be read") : ""
        status: !page.probed ? qsTr("Reading") : (page.listFailed ? qsTr("Not readable") : (page.mice.length + page.touchpads.length > 0 ? qsTr("Ready") : qsTr("No device")))
        level: !page.probed || page.mice.length + page.touchpads.length === 0 ? -1 : 0
        live: page.mice.length > 0 ? String(page.mice[0].name || "") : ""
        readouts: [
            { label: qsTr("Mice"), value: page.probed ? String(page.mice.length) : "—" },
            { label: qsTr("Touchpads"), value: page.probed ? String(page.touchpads.length) : "—" },
            { label: qsTr("Focus follows"), value: page.follow ? qsTr("On") : qsTr("Off") }
        ]
    }

    // ══ POINTER ════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Pointer")
        tone: page.tone
        note: page.probed && page.mice.length === 0
              ? qsTr("No mouse is connected. These settings still apply to any you plug in.")
              : ""

        SetRow {
            icon: "gauge"
            title: qsTr("Speed")
            sub: qsTr("How far the pointer travels for the same movement of your hand")

            SetSlider {
                key: "mouse_sensitivity"
                tone: page.tone
                from: -1; to: 1; snap: 0.05; defaultValue: 0
                format: function (v) {
                    if (Math.abs(v) < 0.001) return qsTr("Default");
                    return (v > 0 ? "+" : "") + Math.round(v * 100) + "%";
                }
            }
        }

        SetRow {
            icon: "cur"
            title: qsTr("Acceleration")
            sub: qsTr("Adaptive goes further when you move quickly · Flat is one to one")

            SetChoice {
                key: "mouse_accel_profile"
                defaultValue: "adaptive"
                tone: page.tone
                options: [
                    { value: "adaptive", label: qsTr("Adaptive") },
                    { value: "flat",     label: qsTr("Flat") }
                ]
            }
        }

        SetRow {
            title: qsTr("Natural scrolling")
            sub: qsTr("Content follows your fingers instead of the wheel")
            SetSwitch { key: "mouse_natural_scroll"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Scroll speed")
            sub: qsTr("Lines moved per notch of the wheel")

            SetSlider {
                key: "mouse_scroll_factor"
                tone: page.tone
                from: 0.2; to: 4.0; snap: 0.1; defaultValue: 1.0
                suffix: "×"
            }
        }

        SetRow {
            title: qsTr("Swap buttons")
            sub: qsTr("Left-handed layout · the right button becomes the main one")
            SetSwitch { key: "mouse_left_handed"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            icon: "cur"
            title: qsTr("Focus follows pointer")
            sub: page.follow ? qsTr("On · windows become active when the pointer moves over them")
                             : qsTr("Off · a click makes a window active; the pointer only decides where you scroll")
            SetSwitch {
                tone: page.tone
                checked: page.follow
                onToggled: function (v) { SettingsStore.setValue("mouse_follow", v ? 1 : 2); }
            }
        }
    }

    // ══ TOUCHPAD ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Touchpad")
        tone: page.tone
        visible: page.touchpads.length > 0
        note: page.touchpads.length > 0
              ? qsTr("Detected: %1").arg(page.touchpads[0].name) : ""

        SetRow {
            title: qsTr("Tap to click")
            sub: qsTr("A tap counts as a click, without pressing the pad down")
            SetSwitch { key: "touchpad_tap"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            title: qsTr("Natural scrolling")
            sub: qsTr("Content follows your fingers")
            SetSwitch { key: "touchpad_natural_scroll"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            title: qsTr("Ignore while typing")
            sub: qsTr("Stops the cursor jumping when your palm brushes the pad mid-sentence")
            SetSwitch { key: "touchpad_dwt"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Tap and drag")
            sub: qsTr("Tap, then touch down again and slide to drag something")
            SetSwitch { key: "touchpad_tap_drag"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Two-finger click")
            sub: qsTr("Pressing the pad with two fingers is a right click · off uses the pad's corners")
            SetSwitch { key: "touchpad_two_finger_click"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            icon: "gauge"
            title: qsTr("Pointer speed")
            sub: qsTr("Same as Speed under Pointer · touchpad and mouse share it")
            SetSlider {
                key: "mouse_sensitivity"
                tone: page.tone
                from: -1; to: 1; snap: 0.05; defaultValue: 0
                format: function (v) {
                    if (Math.abs(v) < 0.001) return qsTr("Default");
                    return (v > 0 ? "+" : "") + Math.round(v * 100) + "%";
                }
            }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Scroll speed")
            sub: qsTr("Touchpad scroll speed")

            SetSlider {
                key: "touchpad_scroll_factor"
                tone: page.tone
                from: 0.2; to: 3.0; snap: 0.1; defaultValue: 1.0
                suffix: "×"
            }
        }
    }

    // ══ GESTURES (read from the compositor's own configuration) ════════
    SetCard {
        heading: qsTr("Touchpad gestures")
        tone: page.tone
        visible: page.touchpads.length > 0
        note: qsTr("What swiping on the touchpad does. These come from the desktop's configuration and are shown here, not changed here.")

        SetRow {
            visible: page.gesturesProbed && page.gestures.length === 0
            icon: "mouse"
            title: qsTr("No gestures are set up")
            sub: qsTr("Nothing is bound to a swipe or a pinch")
        }

        Repeater {
            model: page.gestures
            delegate: SetRow {
                id: grow
                required property var modelData
                icon: "mouse"
                title: page.gestureText(grow.modelData)
                sub: page.gestureDoes(grow.modelData)
            }
        }
    }

    // ══ WHAT IS ATTACHED ═══════════════════════════════════════════════
    SetCard {
        heading: qsTr("Attached devices")
        tone: page.tone

        SetRow {
            visible: page.probed && page.mice.length === 0 && page.touchpads.length === 0
            icon: "mouse"
            title: qsTr("Mice and touchpads")
            sub: page.listFailed ? qsTr("The list could not be read, so attached devices cannot be shown")
                                 : qsTr("No mouse or touchpad is reported")
        }

        Repeater {
            model: page.mice.concat(page.touchpads)
            delegate: SetRow {
                required property var modelData
                icon: "mouse"
                title: String(modelData.name || qsTr("Pointing device"))
                sub: /touchpad|trackpad|synaptics|glidepoint/i.test(String(modelData.name || ""))
                     ? qsTr("Touchpad") : qsTr("Mouse")
                valueText: modelData.defaultSpeed !== undefined
                           ? qsTr("Default speed %1").arg(modelData.defaultSpeed) : ""
            }
        }

        // The directive asks for polling rate. It is genuinely readable — a
        // property of the device's own firmware, not a system setting: there
        // is no control here that changes it, so it is shown as a fact only.
        SetRow {
            icon: "clock"      // how often it reports (it wore the lightning bolt, from "rate")
            title: qsTr("Polling rate")
            sub: page.pollText !== ""
                 ? qsTr("Reported by the device")
                 : qsTr("No USB pointing device is reporting a rate")
            valueText: page.pollText === "" ? "—" : page.pollText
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

    SetResetRow {
        what: qsTr("Mouse & touchpad")
        keys: ["mouse_sensitivity", "mouse_accel_profile", "mouse_natural_scroll",
               "mouse_scroll_factor", "mouse_left_handed", "mouse_follow",
               "touchpad_tap", "touchpad_natural_scroll", "touchpad_dwt",
               "touchpad_scroll_factor", "touchpad_tap_drag", "touchpad_two_finger_click"]
    }
}
