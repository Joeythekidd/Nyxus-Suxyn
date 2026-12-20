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
import QtQuick.Layouts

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

    readonly property bool follow: SettingsStore.numberValue("mouse_follow", 1) !== 0

    // touchpad-page-1212: the gestures the compositor's config sets up (`gesture = 3, horizontal, workspace`),
    // read and said in plain words. Read only: this page does not add or remove a gesture.
    property var gestures: []
    property bool gesturesRead: false
    function _gestureWords(line) {
        var p = String(line).replace(/^[^=]*=/, "").split(",");
        if (p.length < 3) return null;
        var n = parseInt(p[0].trim(), 10), dir = p[1].trim().toLowerCase(), act = p[2].trim().toLowerCase();
        if (isNaN(n) || act === "unset") return null;
        var how = page._gestureHow(n, dir);
        var what = act === "workspace" ? qsTr("Switches workspace")
                 : act === "special" ? qsTr("Shows the scratch workspace")
                 : act === "fullscreen" ? qsTr("Makes the window full screen")
                 : act === "float" ? qsTr("Floats the window")
                 : act === "close" ? qsTr("Closes the window")
                 : act === "move" ? qsTr("Moves the window")
                 : act === "resize" ? qsTr("Resizes the window")
                 : act === "dispatcher" ? qsTr("Runs a shortcut")
                 : act;
        return { n: n, dir: dir, title: how, sub: what };
    }
    function _gestureHow(n, dir) {
        return dir === "horizontal" ? qsTr("%1-finger swipe sideways").arg(n)
             : dir === "vertical" ? qsTr("%1-finger swipe up or down").arg(n)
             : dir === "left" ? qsTr("%1-finger swipe left").arg(n)
             : dir === "right" ? qsTr("%1-finger swipe right").arg(n)
             : dir === "up" ? qsTr("%1-finger swipe up").arg(n)
             : dir === "down" ? qsTr("%1-finger swipe down").arg(n)
             : dir === "pinchin" ? qsTr("%1-finger pinch in").arg(n)
             : dir === "pinchout" ? qsTr("%1-finger pinch out").arg(n)
             : dir === "pinch" ? qsTr("%1-finger pinch").arg(n)
             : qsTr("%1-finger swipe").arg(n);
    }
    // gestures-board-1212: the usual gestures, each on or off, then any other the config sets (always on)
    readonly property var gestureBoard: {
        var std = [[3, "horizontal"], [3, "vertical"], [4, "horizontal"], [4, "vertical"]], out = [], set = {}, i, k;
        for (i = 0; i < page.gestures.length; ++i) set[page.gestures[i].n + "," + page.gestures[i].dir] = page.gestures[i];
        for (i = 0; i < std.length; ++i) {
            k = std[i][0] + "," + std[i][1];
            out.push({ n: std[i][0], dir: std[i][1], title: page._gestureHow(std[i][0], std[i][1]), sub: set[k] ? set[k].sub : qsTr("Not set up"), on: !!set[k] });
            delete set[k];
        }
        for (i = 0; i < page.gestures.length; ++i) {
            k = page.gestures[i].n + "," + page.gestures[i].dir;
            if (set[k]) { out.push({ n: set[k].n, dir: set[k].dir, title: set[k].title, sub: set[k].sub, on: true }); delete set[k]; }
        }
        return out;
    }
    Process {
        id: gestureRead
        running: false
        command: ["grep", "-hE", "^[[:space:]]*gesture[[:space:]]*=", Quickshell.env("HOME") + "/.config/hypr/hyprland.conf"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [], lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var g = page._gestureWords(lines[i]);
                    if (g) out.push(g);
                }
                page.gestures = out;
                page.gesturesRead = true;
            }
        }
        onExited: page.gesturesRead = true        // grep exits 1 when there is none: that is an answer, not a failure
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
        gestureRead.running = true;
    }

    Component.onCompleted: { devices.running = true; polling.running = true; gestureRead.running = true; }

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        heroTitle: !page.probed ? qsTr("Reading your mouse") : page.listFailed ? qsTr("Mice cannot be read") : page.mice.length > 0 ? /[0-9a-f]{4}:[0-9a-f]{2,4}/i.test(String(page.mice[0].name || "")) || !page.mice[0].name ? qsTr("Your pointer") : String(page.mice[0].name).replace(/-/g, " ") : page.touchpads.length > 0 ? qsTr("Touchpad") : qsTr("No mouse found")
        heroSub: page.listFailed ? qsTr("The list could not be read; the settings below still apply") : qsTr("Changes are live: move the pointer and feel them")
        heroReads: [
            { label: qsTr("Speed"), value: String(Math.round(SettingsStore.numberValue("mouse_sensitivity", 0) * 100)), dial: false, frac: (SettingsStore.numberValue("mouse_sensitivity", 0) + 1) / 2, note: SettingsStore.numberValue("mouse_sensitivity", 0) === 0 ? qsTr("the standard speed") : SettingsStore.numberValue("mouse_sensitivity", 0) > 0 ? qsTr("faster than standard") : qsTr("slower than standard") },
            { label: qsTr("Mice"), value: page.probed ? String(page.mice.length) : "", note: page.touchpads.length > 0 ? (page.touchpads.length === 1 ? qsTr("and a touchpad") : qsTr("and %1 touchpads").arg(page.touchpads.length)) : qsTr("no touchpad") },
            { label: qsTr("Focus"), value: page.follow ? qsTr("Follows") : qsTr("By click"), note: page.follow ? qsTr("the window under it wakes") : qsTr("click to wake a window") } ]
        heroActions: Component { Flow { spacing: 8
            SetButton { text: qsTr("Pointer look"); icon: "cur"; onClicked: Bus.openSettings("cursor") }
            SetButton { text: qsTr("Bluetooth"); icon: "bt"; onClicked: Bus.openSettings("bluetooth") }
        } }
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

    // ══ TRY IT (touchpad-page-1212) ═════════════════════════════════════
    // The page's centre-piece: a drawn pad that gets the real pointer, wheel and buttons, so every choice
    // below can be felt the moment it is made. Bare: it is drawn on the page's glass, not in a section pool.
    SetCard {
        heading: qsTr("Try it")
        tone: page.tone
        bare: true
        SetTouchpadStage {
            Layout.fillWidth: true
            Layout.preferredHeight: implicitHeight
            hasTouchpad: page.touchpads.length > 0
            cornerZone: !SettingsStore.boolValue("touchpad_clickfinger", false)
        }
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
            icon: "mouse"
            title: qsTr("Wheel direction")
            sub: qsTr("Which way the page goes when you roll the wheel up · natural scrolling follows your finger")
            minH: 120
            SetPick {
                key: "mouse_natural_scroll"
                defaultValue: false
                tone: page.tone
                options: [
                    { value: false, label: qsTr("Traditional"), art: "wheel-classic" },
                    { value: true,  label: qsTr("Natural"),     art: "wheel-natural" }
                ]
            }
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
            sub: qsTr("Windows become active when the pointer moves over them")
            SetSwitch {
                tone: page.tone
                checked: page.follow
                onToggled: function (v) { SettingsStore.setValue("mouse_follow", v ? 1 : 0); }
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
            icon: "mouse"
            title: qsTr("Scroll direction")
            sub: qsTr("Two fingers move up: the page follows them, or goes the other way like a wheel · natural scrolling")
            minH: 120
            SetPick {
                key: "touchpad_natural_scroll"
                defaultValue: false
                tone: page.tone
                options: [
                    { value: false, label: qsTr("Traditional"), art: "scroll-classic" },
                    { value: true,  label: qsTr("Natural"),     art: "scroll-natural" }
                ]
            }
        }

        SetRow {
            icon: "cur"
            title: qsTr("Tap to click")
            sub: qsTr("A light tap counts as a click, or only a press of the pad does")
            minH: 120
            SetPick {
                key: "touchpad_tap"
                defaultValue: true
                tone: page.tone
                options: [
                    { value: true,  label: qsTr("Tap"),   art: "tap-on" },
                    { value: false, label: qsTr("Press"), art: "tap-off" }
                ]
            }
        }

        SetRow {
            icon: "cur"
            title: qsTr("Right click on the pad")
            sub: qsTr("Press the bottom right corner of the pad, or press anywhere with two fingers")
            minH: 120
            SetPick {
                key: "touchpad_clickfinger"
                defaultValue: false
                tone: page.tone
                options: [
                    { value: false, label: qsTr("Corner"),      art: "rc-corner" },
                    { value: true,  label: qsTr("Two fingers"), art: "rc-two" }
                ]
            }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Two-finger tap")
            sub: qsTr("What a tap with two fingers does · a three-finger tap does the other")
            available: SettingsStore.boolValue("touchpad_tap", true)
            unavailableReason: qsTr("Turn on Tap to click to use two-finger taps")
            SetChoice {
                key: "touchpad_tap_map"
                defaultValue: "lrm"
                tone: page.tone
                options: [
                    { value: "lrm", label: qsTr("Right click") },
                    { value: "lmr", label: qsTr("Middle click") }
                ]
            }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Tap and drag")
            sub: qsTr("Tap, then touch again and move to drag something")
            available: SettingsStore.boolValue("touchpad_tap", true)
            unavailableReason: qsTr("Turn on Tap to click to drag with a tap")
            SetSwitch { key: "touchpad_tap_drag"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "lock"
            title: qsTr("Drag lock")
            sub: qsTr("A drag keeps hold when you lift your finger for a moment to reposition")
            SetSwitch { key: "touchpad_drag_lock"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Three-finger drag")
            sub: qsTr("Moving three fingers drags, as if the button were held · this takes the place of three-finger swipes")
            SetSwitch { key: "touchpad_drag_3fg"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Middle click with both buttons")
            sub: qsTr("Pressing left and right together makes a middle click")
            SetSwitch { key: "touchpad_middle_emulation"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Ignore while typing")
            sub: qsTr("Stops the cursor jumping when your palm brushes the pad mid-sentence")
            SetSwitch { key: "touchpad_dwt"; defaultValue: true; tone: page.tone }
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

    // ══ GESTURES (touchpad-page-1212) ═══════════════════════════════════
    // What several fingers do. The gestures themselves are set in the compositor's config and are READ here,
    // one row each, so the page says what is really set up. How the workspace swipe FEELS is set here.
    SetCard {
        heading: qsTr("Gestures")
        tone: page.tone
        visible: page.touchpads.length > 0
        summary: Theme.mxBleed && page.gesturesRead ? qsTr("%1 on").arg(page.gestures.length) : ""
        note: Theme.mxBleed ? qsTr("Which gestures exist is set in the desktop's own configuration. This shows the ones that are on; how the swipe feels is set here.") : ""

        // gestures-board-1212 (black look): every gesture as a picture, lit when it is on, dim when it is not
        Item {
            visible: Theme.mxBleed && page.gesturesRead
            Layout.fillWidth: true
            implicitHeight: gestureBoardView.implicitHeight + 2 * Theme.s5
            SetGestureBoard {
                id: gestureBoardView
                x: Theme.s5; y: Theme.s5
                width: parent.width - 2 * Theme.s5
                items: page.gestureBoard
            }
        }
        Repeater {
            model: Theme.mxBleed ? [] : page.gestures
            SetRow {
                required property var modelData
                icon: "mouse"
                title: modelData.title
                sub: modelData.sub
                chip: qsTr("On")
                chipTone: "ok"
            }
        }
        SetRow {
            visible: !Theme.mxBleed && page.gesturesRead && page.gestures.length === 0
            icon: "mouse"
            title: qsTr("No gestures are set up")
            sub: qsTr("Gestures are read from the compositor's config; none are written there")
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Swipe direction")
            sub: qsTr("Three fingers slide left: the desktop slides with them, or the other way")
            minH: 120
            SetPick {
                key: "touchpad_swipe_invert"
                defaultValue: true
                tone: page.tone
                options: [
                    { value: true,  label: qsTr("Follows fingers"), art: "swipe-follow" },
                    { value: false, label: qsTr("Opposite"),        art: "swipe-opposite" }
                ]
            }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Swipe length")
            sub: qsTr("How far your fingers travel to cross to the next workspace")
            SetSlider {
                key: "touchpad_swipe_distance"
                tone: page.tone
                from: 100; to: 600; snap: 25; defaultValue: 300
                format: function (v) { return Math.round(v) + " px"; }
            }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("Keep swiping")
            sub: qsTr("One long swipe can carry on past the next workspace")
            SetSwitch { key: "touchpad_swipe_forever"; defaultValue: false; tone: page.tone }
        }

        SetRow {
            icon: "mouse"
            title: qsTr("New workspace at the end")
            sub: qsTr("Swiping past the last workspace opens a new empty one")
            SetSwitch { key: "touchpad_swipe_create_new"; defaultValue: true; tone: page.tone }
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
               "touchpad_scroll_factor", "touchpad_clickfinger", "touchpad_tap_map",
               "touchpad_tap_drag", "touchpad_drag_lock", "touchpad_drag_3fg",
               "touchpad_middle_emulation", "touchpad_swipe_invert",
               "touchpad_swipe_distance", "touchpad_swipe_forever",
               "touchpad_swipe_create_new"]
    }
}
