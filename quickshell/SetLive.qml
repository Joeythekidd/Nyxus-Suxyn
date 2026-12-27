// SetLive.qml - settings-hub-1211: what each Settings page is DOING right now, in a few words, for Home's rooms and
// every section's page tiles ("Laptop speakers · 52%", "Maple House 5G", "3 updates waiting"). Read from what the shell
// already knows (Sys, UpdateWatch, NetWatch, the settings store): nothing is started, nothing is written, and a page
// whose state is not known here gives "" so its tile shows what the page is for instead.
// Use inside a binding: `line: live.of(key)` follows every reading it touches.
import Quickshell
import Quickshell.Wayland
import QtQuick

QtObject {
    id: lv
    property string protText: ""        // the window's own protection probe hands these in ("" = not read yet)
    property string fwText: ""
    property string sbText: ""
    property string userText: ""
    property string hostText: ""
    property string cpuText: ""

    function join(a) { return a.filter(function (x) { return x !== "" && x !== undefined && x !== null; }).join(" · "); }
    function on(k, d) { return SettingsStore.boolValue(k, d); }
    readonly property int btCount: { var n = 0, d = Sys.btDevices || []; for (var i = 0; i < d.length; i++) if (d[i] && Sys.btLinked(d[i])) n++; return n; }
    readonly property string netLine: Sys.wifiOn && Sys.wifiConnected ? Sys.wifiName
                                    : Sys.netKind === "wired" ? qsTr("Wired") : !Sys.wifiOn && Sys.hasWifi ? qsTr("Wi-Fi off") : qsTr("Not connected")
    readonly property string diskLine: typeof Sys.diskText === "string" && Sys.diskText !== "" && isFinite(Sys.diskPercent) ? qsTr("%1% used").arg(Sys.diskPercent) : ""

    function of(key) {
        if (String(key).indexOf("room:") === 0) return lv.room(String(key).slice(5));
        switch (key) {
        case "display": { var s = Quickshell.screens; return s.length === 0 ? "" : s.length > 1 ? qsTr("%1 displays").arg(s.length) : s[0].width + " × " + s[0].height; }
        case "sound": return Sys.sink ? lv.join([Sys.sinkLabel(Sys.sink), Sys.muted ? qsTr("muted") : Math.round(Sys.volume * 100) + "%"]) : qsTr("No output device");
        case "notifications": { var n = Sys.notifications && Sys.notifications.values ? Sys.notifications.values.length : 0;
            return Sys.dnd ? qsTr("Do not disturb is on") : n > 0 ? qsTr("%1 waiting").arg(n) : qsTr("On · nothing waiting"); }
        case "power": return Sys.hasBattery ? lv.join([Sys.batteryPercent + "%", String(Sys.batteryStatusWord || "").toLowerCase()]) : "";
        case "storage": return lv.diskLine;
        case "health": return Sys.cpuTempC > 0 ? qsTr("%1 °C · memory %2%").arg(Sys.cpuTempC).arg(Sys.memPercent) : "";
        case "bluetooth": return !Sys.btAdapter ? qsTr("No adapter") : !Sys.btOn ? qsTr("Off") : lv.btCount > 0 ? qsTr("%1 connected").arg(lv.btCount) : qsTr("On · nothing connected");
        case "usb": return lv.on("usb_notify", true) ? qsTr("Tells you when a device is plugged in") : qsTr("Plug-in notices are off");
        case "keyboard": return qsTr("Layout %1").arg(HyprApply.kbLayout.toUpperCase().split(",").join(", "));
        case "network": return lv.netLine;
        case "appearance": return Theme.mxBleed ? qsTr("Black from the glass") : Theme.lookMagma ? qsTr("Ember") : qsTr("Glacier");
        case "wallpaper": { var k = SettingsStore.stringValue("sky_mode", "headliner"); return k === "headliner" ? qsTr("Starlight") : k === "layered" ? qsTr("Layers") : qsTr("Picture"); }
        case "screenlock": return lv.on("lock_notifications", true) ? (lv.on("lock_notifications_hide_body", false) ? qsTr("Notices shown, words hidden") : qsTr("Notices shown")) : qsTr("Notices hidden");
        case "fonts": return lv.join([SettingsStore.stringValue("ui_font_family", "Inter"), Math.round(100 * SettingsStore.numberValue("font_scale", 1)) + "%"]);
        case "cursor": return qsTr("%1 px").arg(SettingsStore.numberValue("cursor_size", 24));
        case "widgets": { if (!lv.on("widgets_enabled", true)) return qsTr("Off"); var w = ["clock", "vitals", "weather", "calendar", "sticky", "photos"], c = 0;
            for (var i = 0; i < w.length; i++) if (lv.on("widget_" + w[i], true)) c++; if (lv.on("widget_nowplaying", false)) c++; return qsTr("%1 on the desktop").arg(c); }
        case "dock": return lv.on("swirl_enabled", true) ? qsTr("Swirls on") : qsTr("Swirls off");
        case "account": return lv.userText;
        case "datetime": return lv.join([Qt.formatTime(lv.now, lv.on("clock_24h", false) ? "HH:mm" : "h:mm AP"), SettingsStore.stringValue("clock_timezone", "").split("/").pop().replace(/_/g, " ")]);
        case "language": return Qt.locale().nativeLanguageName !== "" ? Qt.locale().nativeLanguageName : Qt.locale().name;
        case "access": { var a = []; if (lv.on("high_contrast", false)) a.push(qsTr("High contrast")); if (lv.on("reduced_motion", false)) a.push(qsTr("Reduce motion"));
            if (lv.on("reduced_transparency", false)) a.push(qsTr("Reduce transparency")); if (lv.on("sticky_keys", false)) a.push(qsTr("Sticky keys")); if (lv.on("mono_audio", false)) a.push(qsTr("Mono sound"));
            if (SettingsStore.stringValue("colour_vision_filter", "off") !== "off") a.push(qsTr("Colour filter")); return a.length === 0 ? qsTr("Nothing switched on") : a.length < 3 ? a.join(" · ") : qsTr("%1 helpers on").arg(a.length); }
        case "security": return lv.protText;
        case "firewall": return lv.fwText;
        case "secboot": return lv.sbText;
        case "updates": return UpdateWatch.restartNeeded ? qsTr("Restart to finish updating") : UpdateWatch.count > 0 ? UpdateWatch.label : UpdateWatch.checkedAt > 0 ? qsTr("Up to date") : qsTr("Not checked yet");
        case "about": return lv.hostText;
        case "hardware": return lv.cpuText;
        }
        return "";
    }
    // ── the room tiles (settings-hub-1211 follow-up): two to four figures of a page, and the one or two things to do there.
    // A figure nobody knows yet is left out, never guessed. acts: { t, i, k: a page to open } or { t, i, f: what to do }.
    property var mf: ({})                // the window's machine facts and protection probe (user, host, cpu, mem, os, kernel, admin, prot, fw, enc, sb)
    function yn(k, d) { return lv.on(k, d) ? qsTr("On") : qsTr("Off"); }
    function num(k, d) { return SettingsStore.numberValue(k, d); }
    function str(k, d) { return SettingsStore.stringValue(k, d); }
    function known(a) { return a.filter(function (x) { return x && x[1] !== "" && x[1] !== undefined && x[1] !== null && String(x[1]) !== "NaN"; }); }
    readonly property int appCount: DesktopEntries.applications ? DesktopEntries.applications.values.filter(function (a) { return a && !a.noDisplay; }).length : 0
    function cap(w) { w = String(w).replace(/[-_]/g, " "); return w.charAt(0).toUpperCase() + w.slice(1); }
    // T-0242 fault 8: a protection reading whose reader died is unknown, not off. The window says
    // so per reading (fwKnown/encKnown/sbKnown in mf); an mf without the flags (an older caller)
    // behaves as before.
    function mfKnown(m, k) { return m[k] === undefined ? true : m[k] === true; }
    function facts(key) {
        var m = lv.mf || {}, pr = m.prot === true;
        switch (key) {
        case "display": return lv.known([[qsTr("Brightness"), lv.num("display_brightness", 80) + "%"], [qsTr("Night light"), lv.yn("display_nightlight", false)], [qsTr("Text size"), Math.round(100 * lv.num("font_scale", 1)) + "%"], [qsTr("Colour profile"), lv.str("display_icc_profile", "") === "" ? qsTr("The screen's own") : qsTr("Added")]]);
        case "sound": return lv.known([[qsTr("Volume"), Sys.sink ? Math.round(Sys.volume * 100) + "%" : ""], [qsTr("Microphone"), Sys.source ? (Sys.micMuted ? qsTr("Muted") : qsTr("On")) : qsTr("None")], [qsTr("Desktop sounds"), lv.yn("ui_sounds", true)]]);
        case "notifications": return lv.known([[qsTr("Do not disturb"), Sys.dnd ? qsTr("On") : qsTr("Off")], [qsTr("Stay for"), qsTr("%1 seconds").arg(lv.num("toast_seconds", 6))], [qsTr("At once"), String(lv.num("toast_stack", 3))], [qsTr("Corner"), lv.cap(lv.str("toast_corner", "bottom-right"))]]);
        case "power": return lv.known([[qsTr("Running on"), !Sys.hasBattery || Sys.batteryCharging ? qsTr("Mains") : qsTr("Battery")], [qsTr("Charge"), Sys.hasBattery ? Sys.batteryPercent + "%" : ""], [qsTr("Processor"), Sys.cpuTempC > 0 ? Sys.cpuTempC + " °C" : ""], [qsTr("Up for"), Sys.uptimeText]]);
        case "idle": return lv.known([[qsTr("Up for"), Sys.uptimeText], [qsTr("Lock screen"), lv.on("lock_notifications", true) ? qsTr("Shows notices") : qsTr("No notices")]]);
        case "storage": return lv.known([[qsTr("Used"), lv.diskLine !== "" ? Sys.diskText : ""], [qsTr("Warns when full"), lv.yn("disk_warn", true)], [qsTr("Old downloads"), qsTr("After %1 days").arg(lv.num("diskfree_dl_days", 90))]]);
        case "drives": return lv.known([[qsTr("Plugged in"), UsbWatch.scanned ? String(UsbWatch.devices.length) : ""], [qsTr("System disk"), lv.diskLine]]);
        case "compositor": return lv.known([[qsTr("Snap by dragging"), lv.yn("win_snap_drag", true)], [qsTr("Alt+Tab"), lv.on("alttab_all_desktops", true) ? qsTr("Every desktop") : qsTr("This desktop")], [qsTr("Frost"), lv.yn("frost_enabled", false)]]);
        case "station": return lv.known([[qsTr("Grid"), Rooms.enabled ? Rooms.cols + " × " + Rooms.rows : qsTr("Off")], [qsTr("Name on arrival"), lv.yn("station_plate", true)]]);
        case "sessions": return lv.known([[qsTr("Windows open"), String(ToplevelManager.toplevels ? ToplevelManager.toplevels.values.length : "")], [qsTr("Rooms"), Rooms.enabled ? String(Rooms.cols * Rooms.rows) : ""]]);
        case "health": return lv.known([[qsTr("Processor"), Sys.cpuPercent + "%"], [qsTr("Memory"), Sys.memText !== "" ? Sys.memPercent + "%" : ""], [qsTr("Temperature"), Sys.cpuTempC > 0 ? Sys.cpuTempC + " °C" : ""], [qsTr("Up for"), Sys.uptimeText]]);
        case "bluetooth": return lv.known([[qsTr("Connected"), Sys.btAdapter ? String(lv.btCount) : qsTr("No adapter")], [qsTr("Paired"), Sys.btAdapter ? String((Sys.btMine || []).length) : ""]]);
        case "phone": return lv.known([[qsTr("Phone link"), lv.yn("phone_link_enabled", false)], [qsTr("Nearby"), NearbyShare.enabled ? String(NearbyShare.deviceCount) : qsTr("Off")]]);
        case "printers": return lv.known([[qsTr("Paper"), lv.str("print_paper", "") !== "" ? lv.str("print_paper", "") : qsTr("From your region")]]);
        case "usb": return lv.known([[qsTr("Plugged in"), UsbWatch.scanned ? String(UsbWatch.devices.length) : ""], [qsTr("Plug-in notices"), lv.yn("usb_notify", true)]]);
        case "mouse": return lv.known([[qsTr("Speed"), (lv.num("mouse_sensitivity", 0) > 0 ? "+" : "") + Math.round(100 * lv.num("mouse_sensitivity", 0)) + "%"], [qsTr("Windows follow it"), lv.num("mouse_follow", 1) > 0 ? qsTr("On") : qsTr("Off")]]);
        case "keyboard": return lv.known([[qsTr("Repeats"), qsTr("%1 a second").arg(lv.num("kb_repeat_rate", 25))], [qsTr("Starts after"), lv.num("kb_repeat_delay", 600) + " ms"]]);
        case "shortcuts": return lv.known([[qsTr("Switch windows"), lv.on("alttab_on", true) ? "Alt+Tab" : qsTr("Off")], [qsTr("Layout"), HyprApply.kbLayout.toUpperCase()]]);
        case "network": return lv.known([[qsTr("Wi-Fi"), !Sys.hasWifi ? qsTr("No adapter") : Sys.wifiOn ? qsTr("On") : qsTr("Off")], [qsTr("Signal"), Sys.wifiOn && Sys.netWifiQual >= 0 ? Math.min(100, Math.round(Sys.netWifiQual / 0.7)) + "%" : ""], [qsTr("Airplane mode"), NetWatch.airplaneOn ? qsTr("On") : qsTr("Off")], [qsTr("Hotel sign-in"), NetWatch.portal ? qsTr("Waiting") : qsTr("None needed")]]);
        case "sharing": return lv.known([[qsTr("Nearby Share"), NearbyShare.enabled ? qsTr("On") : qsTr("Off")], [qsTr("Saves to"), String(NearbyShare.folder).split("/").filter(function (x) { return x !== ""; }).pop()], [qsTr("Trusted devices"), NearbyShare.trusted ? String(NearbyShare.trusted.length || 0) : ""], [qsTr("Over"), lv.netLine]]);
        case "appearance": return lv.known([[qsTr("Light"), Theme.mxBleed ? qsTr("White") : ""], [qsTr("Music on the bar"), lv.yn("bar_spectrum", true)], [qsTr("Swirls"), lv.yn("swirl_enabled", true)], [qsTr("Lyrics online"), lv.yn("lyrics_online", false)]]);
        case "wallpaper": return lv.known([[qsTr("Live sky"), lv.str("sky_mode", "headliner") === "headliner" ? qsTr("On") : lv.str("sky_mode", "headliner") === "layered" ? qsTr("Layers") : qsTr("Off")], [qsTr("Moving picture"), lv.yn("living_wallpaper", false)]]);
        case "screenlock": return lv.known([[qsTr("Earth"), lv.yn("lock_earth_on", true)], [qsTr("Moon"), lv.yn("lock_moon_on", false)], [qsTr("Music controls"), lv.yn("lock_media_control", false)]]);
        case "fonts": return lv.known([[qsTr("Code"), lv.str("ui_font_mono", "JetBrainsMono Nerd Font").replace(/ Nerd Font.*$/, "")], [qsTr("Smoothing"), lv.str("font_rgba", "rgb") === "none" ? qsTr("Greyscale") : qsTr("Subpixel")], [qsTr("Hinting"), lv.yn("font_hinting", true)]]);
        case "cursor": return lv.known([[qsTr("Theme"), lv.str("cursor_theme", "") !== "" ? lv.str("cursor_theme", "") : qsTr("Nyxus")], [qsTr("Size"), lv.num("cursor_size", 24) + " px"]]);
        case "widgets": return lv.known([[qsTr("Clock"), lv.yn("widget_clock", true)], [qsTr("Weather"), lv.yn("widget_weather", true)], [qsTr("Calendar"), lv.yn("widget_calendar", true)]]);
        case "dock": return lv.known([[qsTr("Start button"), lv.str("bar_start", "mark") === "word" ? qsTr("Name") : qsTr("Mark")], [qsTr("Music on the bar"), lv.yn("bar_spectrum", true)]]);
        case "apps": return lv.known([[qsTr("Installed"), String(lv.appCount)], [qsTr("Updates"), UpdateWatch.checkedAt > 0 || UpdateWatch.count > 0 ? String(UpdateWatch.count) : qsTr("Not checked")]]);
        case "store-search": return lv.known([[qsTr("Flatpak"), lv.yn("app_store_include_flatpak", true)], [qsTr("AUR"), lv.yn("app_store_include_aur", false)]]);
        case "app-store": return lv.known([[qsTr("Asks first"), lv.on("app_store_confirm_install", true) ? qsTr("Yes") : qsTr("No")], [qsTr("Flatpak"), lv.yn("app_store_include_flatpak", true)]]);
        case "app-terminal": return lv.known([[qsTr("Text"), lv.num("term_font_size", 12) + " pt"], [qsTr("Glass"), lv.num("term_opacity", 88) + "%"]]);
        case "app-monitor": return lv.known([[qsTr("Processor"), Sys.cpuPercent + "%"], [qsTr("Memory"), Sys.memText !== "" ? Sys.memPercent + "%" : ""]]);
        case "app-control": return lv.known([[qsTr("Processor"), Sys.cpuTempC > 0 ? Sys.cpuTempC + " °C" : ""], [qsTr("Sensors"), HardwareCaps.probed ? String(HardwareCaps.temps.length) : ""]]);
        case "account": return lv.known([[qsTr("Sign-in name"), m.user], [qsTr("Type"), m.user ? (m.admin === "yes" ? qsTr("Administrator") : qsTr("Standard")) : ""], [qsTr("Picture"), m.user ? (m.avatar ? qsTr("Yours") : qsTr("Initials")) : ""], [qsTr("This computer"), m.host]]);
        case "online": return lv.known([[qsTr("Connection"), lv.netLine], [qsTr("Brings in"), qsTr("Calendars")], [qsTr("Passwords"), qsTr("System keyring")], [qsTr("Writes back"), qsTr("Never: read only")]]);
        case "datetime": return lv.known([[qsTr("Clock"), lv.on("clock_24h", false) ? qsTr("24-hour") : qsTr("12-hour")], [qsTr("Seconds"), lv.on("clock_seconds", false) ? qsTr("Shown") : qsTr("Hidden")], [qsTr("Today"), Qt.formatDate(lv.now, "ddd d MMMM")], [qsTr("From UTC"), lv.offset()]]);
        case "language": return lv.known([[qsTr("Region"), Qt.locale().nativeTerritoryName || Qt.locale().name], [qsTr("Keyboard"), HyprApply.kbLayout.toUpperCase()], [qsTr("Short date"), Qt.locale().toString(lv.now, Locale.ShortFormat).split(" ")[0].replace(/,$/, "")], [qsTr("Number"), Number(1234567.89).toLocaleString(Qt.locale(), "f", 2)]]);
        case "security": return lv.known([[qsTr("Protections"), pr ? (lv.mfKnown(m, "allKnown") ? qsTr("%1 of 3 on").arg(m.score) : qsTr("Not fully checked")) : ""], [qsTr("Encryption"), pr && lv.mfKnown(m, "encKnown") ? (m.enc ? qsTr("On") : qsTr("None")) : ""]]);
        case "privacy": return lv.known([[qsTr("Microphone"), PrivacyWatch.mic ? qsTr("In use") : qsTr("Not in use")], [qsTr("Camera"), PrivacyWatch.camera ? qsTr("In use") : qsTr("Not in use")], [qsTr("Screen"), PrivacyWatch.screen ? qsTr("Being shared") : qsTr("Not shared")]]);
        case "permissions": return lv.known([[qsTr("Hearing you"), String((PrivacyWatch.micApps || []).length)], [qsTr("Seeing you"), String((PrivacyWatch.camApps || []).length)]]);
        case "firewall": return lv.known([[qsTr("Inbound"), pr && lv.mfKnown(m, "fwKnown") ? (m.fw ? qsTr("Blocked unless asked") : qsTr("Open")) : ""], [qsTr("Network"), lv.netLine]]);
        case "screen_share": return lv.known([[qsTr("Right now"), PrivacyWatch.screen ? qsTr("Being shared") : qsTr("Not shared")], [qsTr("Asks first"), qsTr("Always")]]);
        case "secboot": return lv.known([[qsTr("At start"), pr && lv.mfKnown(m, "sbKnown") ? (m.sb ? qsTr("Signed systems only") : qsTr("Any system")) : ""], [qsTr("Changed in"), qsTr("Firmware menu")]]);
        case "updates": return lv.known([[qsTr("Waiting"), UpdateWatch.checkedAt > 0 || UpdateWatch.count > 0 ? String(UpdateWatch.count) : ""], [qsTr("Last check"), UpdateWatch.checkedAt > 0 ? UpdateWatch.checkedLabel : qsTr("Never")], [qsTr("Checks by itself"), lv.yn("updates_autocheck", true)], [qsTr("Channel"), lv.cap(lv.str("update_channel", "stable"))]]);
        case "backup": return lv.known([[qsTr("Drives in"), UsbWatch.scanned ? String(UsbWatch.devices.length) : ""], [qsTr("Restore points"), lv.on("updates_snapshot", true) ? qsTr("Before updates") : qsTr("Off")]]);
        case "recovery": return lv.known([[qsTr("Before updates"), lv.on("updates_snapshot", true) ? qsTr("A restore point") : qsTr("Nothing saved")], [qsTr("Last start"), Sys.uptimeText !== "" ? qsTr("%1 ago").arg(Sys.uptimeText) : ""]]);
        case "reset": return lv.known([[qsTr("Your files"), qsTr("Never touched")], [qsTr("First"), qsTr("A backup is made")]]);
        case "about": return lv.known([[qsTr("Name"), m.host], [qsTr("System"), m.os], [qsTr("Kernel"), m.kernel], [qsTr("Up for"), Sys.uptimeText]]);
        case "hardware": return lv.known([[qsTr("Memory"), m.mem], [qsTr("In use"), Sys.cpuPercent + "%"], [qsTr("Temperature"), Sys.cpuTempC > 0 ? Sys.cpuTempC + " °C" : ""], [qsTr("Fans"), HardwareCaps.probed ? (HardwareCaps.hasFanReadings ? String(HardwareCaps.fans.length) : qsTr("Not reported")) : qsTr("Open to read")]]);
        case "services": return lv.known([[qsTr("Processor"), Sys.cpuPercent + "%"], [qsTr("Memory"), Sys.memText !== "" ? Sys.memPercent + "%" : ""]]);
        case "logs": return lv.known([[qsTr("Since"), Sys.uptimeText !== "" ? qsTr("%1 ago").arg(Sys.uptimeText) : ""], [qsTr("Kept"), qsTr("On this computer")]]);
        }
        return [];
    }
    // the live part of a tile's drawing (SetHeroArt state_): rounded, so it is painted again only when it shows
    function artState(key) {
        var m = lv.mf || {};
        switch (String(key).replace("room:", "room-")) {
        case "sound": return { v: Math.round(Sys.volume * 20) / 20, on: !!Sys.sink && !Sys.muted };
        case "notifications": return { on: !Sys.dnd };
        case "power": return { v: Sys.hasBattery ? Math.round(Sys.batteryPercent / 5) / 20 : 1 };
        case "storage": return { v: lv.diskLine !== "" ? Math.round(Sys.diskPercent / 5) / 20 : 0 };
        case "drives": return { v: 0.5 };
        case "idle": return { on: true };
        case "station": return { n: Math.max(Rooms.cols, Rooms.rows) };
        case "bluetooth": case "room-devices": return { on: Sys.btOn, n: lv.btCount };
        case "usb": return { on: UsbWatch.devices.length > 0, n: UsbWatch.devices.length };
        case "network": case "room-network": return { on: Sys.wifiOn, v: Sys.netWifiQual >= 0 ? Math.round(Sys.netWifiQual / 14) / 5 : 0.8 };
        case "sharing": return { on: NearbyShare.enabled };
        case "fonts": return { face: lv.str("ui_font_family", "Inter"), v: Math.min(1, lv.num("font_scale", 1) / 2) };
        case "security": case "room-privacy": return { m: 3, n: m.prot && lv.mfKnown(m, "allKnown") ? m.score : 0, wait: !m.prot || !lv.mfKnown(m, "allKnown") };
        case "account": { var u = lv.userText; return u !== "" ? { t: u.charAt(0).toUpperCase() } : {}; }
        case "room-time": return { d: lv.now.getDate(), f: new Date(lv.now.getFullYear(), lv.now.getMonth(), 1).getDay(), n: new Date(lv.now.getFullYear(), lv.now.getMonth() + 1, 0).getDate() };
        case "room-system": case "room-apps": case "room-personal": return {};
        case "room-about": return {};
        case "secboot": return { m: 1, n: m.prot && m.sb ? 1 : 0, wait: !m.prot || !lv.mfKnown(m, "sbKnown") };
        case "firewall": return { on: m.prot === true && m.fw === true, wait: m.prot !== true || !lv.mfKnown(m, "fwKnown") };
        case "privacy": case "permissions": return { on: PrivacyWatch.any };
        case "screen_share": return { on: PrivacyWatch.screen };
        case "updates": case "room-updates": return { n: UpdateWatch.count, on: true };
        case "app-calculator": return { t: "3.1415" };
        }
        return {};
    }
    function offset() { var o = -lv.now.getTimezoneOffset(), a = Math.abs(o); return (o < 0 ? "−" : "+") + Math.floor(a / 60) + (a % 60 ? ":" + ("0" + a % 60).slice(-2) : "") + " h"; }
    function acts(key) {
        switch (key) {
        case "sound": return Sys.sink ? [{ t: Sys.muted ? qsTr("Unmute") : qsTr("Mute"), i: Sys.muted ? "sound-high" : "sound-off", f: function () { Sys.toggleMute(); } }] : [];
        case "notifications": return [{ t: Sys.dnd ? qsTr("Let alerts through") : qsTr("Do not disturb"), i: "bell", f: function () { Sys.dnd = !Sys.dnd; } }];
        case "apps": return [{ t: qsTr("Find & install apps"), i: "search", k: "store-search" }];
        case "app-store": return [{ t: qsTr("Open the Store"), i: "bag", f: function () { Bus.openStore(); } }];
        case "app-notes": return [{ t: qsTr("Open Notes"), i: "note", f: function () { Bus.openNotes(); } }];
        case "app-calculator": return [{ t: qsTr("Open Calculator"), i: "calc", f: function () { Bus.openCalculator(); } }];
        case "app-media": return [{ t: qsTr("Open Media"), i: "music", f: function () { Bus.openMedia(); } }];
        case "app-weather": return [{ t: qsTr("Open Weather"), i: "cloud", f: function () { Bus.openWeather(); } }];
        case "app-monitor": return [{ t: qsTr("Open System Monitor"), i: "chip", f: function () { Bus.openSysmon(); } }];
        case "app-control": return [{ t: qsTr("Open Hardware"), i: "chip", f: function () { Bus.openHardware(); } }];
        case "account": return [{ t: qsTr("Lock screen"), i: "lock", k: "screenlock" }, { t: qsTr("When it locks"), i: "clock", k: "idle" }];
        case "online": return [{ t: qsTr("Open Calendar"), i: "cal", f: function () { Bus.openCalendar(); } }];
        case "datetime": return [{ t: lv.on("clock_24h", false) ? qsTr("Use 12-hour") : qsTr("Use 24-hour"), i: "clock", f: function () { SettingsStore.setValue("clock_24h", !lv.on("clock_24h", false)); } }, { t: qsTr("Open Clock"), i: "clock", f: function () { Bus.openClockApp(); } }];
        case "language": return [{ t: qsTr("Keyboard"), i: "kb", k: "keyboard" }, { t: qsTr("Fonts"), i: "type", k: "fonts" }];
        case "network": return [{ t: Sys.wifiOn ? qsTr("Turn Wi-Fi off") : qsTr("Turn Wi-Fi on"), i: "wifi", f: function () { Sys.toggleWifi(); } }, { t: qsTr("Firewall"), i: "shield", k: "firewall" }];
        case "sharing": return [{ t: qsTr("Phone"), i: "phone", k: "phone" }, { t: qsTr("Firewall"), i: "shield", k: "firewall" }];
        case "about": return [{ t: qsTr("Check for updates"), i: "refresh", k: "updates" }, { t: qsTr("Take the tour"), i: "help", f: function () { Bus.openTour(); } }];
        case "hardware": return [{ t: qsTr("Open Hardware"), i: "chip", f: function () { Bus.openHardware(); } }, { t: qsTr("Health"), i: "heart", k: "health" }];
        case "updates": return [{ t: qsTr("Open the Store"), i: "bag", f: function () { Bus.openStore(); } }];
        case "backup": return [{ t: qsTr("Drives"), i: "usb", k: "drives" }];
        case "recovery": return [{ t: qsTr("Undo the last update"), i: "refresh", k: "updates" }];
        }
        return [];
    }
    // a whole room in one line
    function room(id) {
        switch (id) {
        case "system": return lv.join([lv.of("display"), Sys.sink ? (Sys.muted ? qsTr("muted") : qsTr("volume %1%").arg(Math.round(Sys.volume * 100))) : "", lv.diskLine]);
        case "devices": return lv.of("bluetooth") === "" ? "" : qsTr("Bluetooth: %1").arg(lv.of("bluetooth").toLowerCase());
        case "network": return lv.netLine;
        case "personal": return lv.join([lv.of("appearance"), lv.of("wallpaper")]);
        case "accounts": return lv.userText;
        case "time": return lv.join([lv.of("datetime"), lv.of("language")]);
        case "access": return lv.of("access");
        case "privacy": return lv.protText;
        case "updates": return lv.of("updates");
        case "about": return lv.hostText;
        }
        return "";
    }
    property date now: new Date()
    property Timer tick: Timer { interval: 15000; repeat: true; running: Bus.settingsOpen; triggeredOnStart: true; onTriggered: lv.now = new Date() }
}
