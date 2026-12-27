// SetRoomHero.qml - settings-hub-1211: what a SECTION of Settings opens with (System, Bluetooth & devices, ...): the
// section drawn, its name, and its three or four most-wanted readings, each opening the page it belongs to. Live values
// only, from what the shell already reads; one that is not known is a dash with the reason.
import Quickshell
import QtQuick
import "SetHeroArt.js" as Art

SetHero {
    id: h
    property string room: ""
    property var live: null
    property var facts: ({})
    signal openKey(string key)
    readonly property var cat: SettingsCatalog.category(h.room)
    function go(k) { return function () { h.openKey(k); }; }
    readonly property bool diskKnown: typeof Sys.diskText === "string" && Sys.diskText !== "" && isFinite(Sys.diskPercent)
    readonly property int bt: h.live ? h.live.btCount : 0
    readonly property var screen0: Prefs.deskScreen      // P1-T5: the desktop's screen, not whichever enumerates first
    readonly property var low: {           // the connected device with the least charge
        var d = Sys.btDevices || [], b = null;
        for (var i = 0; i < d.length; i++) if (d[i] && Sys.btLinked(d[i]) && d[i].batteryAvailable === true && (b === null || d[i].battery < b.battery)) b = d[i];
        return b;
    }
    // Privacy & security: each of the three answers for itself, and an answer that is not there is never "off" (VER-0568)
    readonly property bool protDead: h.facts.protFail === true
    function protSays(known, yes, no) { return h.facts.prot && known ? (yes ? qsTr("On") : no) : ""; }
    function protNote(known, on, yes, no) { return h.facts.prot && known ? (on ? yes : no) : h.facts.prot || h.protDead ? qsTr("Could not be checked") : qsTr("Checking…"); }
    // not all three known: the shield stands without a mark, neither a tick nor a cross (an empty count draws nothing in it)
    readonly property var protShield: h.facts.prot && h.facts.allKnown ? ({ m: 3, n: h.facts.score }) : ({ m: 3, n: "", wait: true })
    art: Art.ROOM[h.room] || "window"
    artState: h.room === "time" && h.live ? h.live.artState("room:time") : h.room === "privacy" ? h.protShield : h.room === "updates" ? ({ n: UpdateWatch.count }) : h.room === "developer" ? ({ v: Sys.cpuPercent / 100 }) : ({})
    title: h.cat ? h.cat.title : ""
    sub: h.cat ? h.cat.blurb : ""
    status: h.room === "privacy" ? (!h.facts.prot ? (h.protDead ? qsTr("Could not be checked") : qsTr("Checking")) : h.facts.fwKnown && !h.facts.fw ? qsTr("Firewall is off")
                                 : !h.facts.allKnown ? qsTr("Not all could be checked") : h.facts.score === 3 ? qsTr("Protected") : qsTr("%1 of 3 on").arg(h.facts.score))
          : h.room === "updates" ? (UpdateWatch.restartNeeded ? qsTr("Restart needed") : UpdateWatch.count > 0 ? UpdateWatch.label : UpdateWatch.checkedAt > 0 ? qsTr("Up to date") : qsTr("Not checked"))
          : h.room === "network" ? (h.live ? h.live.netLine : "") : h.room === "devices" ? (!Sys.btAdapter ? qsTr("No Bluetooth") : Sys.btOn ? qsTr("Bluetooth on") : qsTr("Bluetooth off")) : ""
    statusTone: h.room === "privacy" && (!h.facts.prot || !h.facts.allKnown || !h.facts.fw) ? (h.facts.prot && h.facts.fwKnown && !h.facts.fw ? "hot" : "dim") : h.room === "devices" && !Sys.btOn ? "dim" : h.room === "updates" && UpdateWatch.checkedAt <= 0 && UpdateWatch.count <= 0 ? "dim" : "ok"
    reads: {
        switch (h.room) {
        case "system": return [
            { label: qsTr("Display"), value: h.screen0 ? h.screen0.width + "×" + h.screen0.height : "", note: Quickshell.screens.length > 1 ? qsTr("%1 screens").arg(Quickshell.screens.length) : h.screen0 ? String(h.screen0.name) : "", words: true, go: h.go("display") },
            { label: qsTr("Volume"), value: Sys.sink ? String(Math.round(Sys.volume * 100)) : "", unit: "%", frac: Sys.sink ? Sys.volume : 0, note: Sys.sink ? (Sys.muted ? qsTr("Muted") : Sys.sinkLabel(Sys.sink)) : qsTr("No output device"), go: h.go("sound") },
            { label: qsTr("Storage"), usage: true, value: h.diskKnown ? String(Sys.diskPercent) : "", unit: "%", frac: h.diskKnown ? Sys.diskPercent / 100 : 0, hot: h.diskKnown && Sys.diskPercent >= 90, hotText: qsTr("FULL"), note: h.diskKnown ? Sys.diskText : qsTr("Measuring…"), go: h.go("storage") },
            Sys.hasBattery ? { label: qsTr("Battery"), value: String(Sys.batteryPercent), unit: "%", frac: Sys.batteryPercent / 100, note: String(Sys.batteryStatusWord), go: h.go("power") }
                           : { label: qsTr("Processor"), value: String(Sys.cpuPercent), unit: "%", spark: Sys.histCpu, sparkMax: 100, note: Sys.cpuTempC > 0 ? Sys.cpuTempC + " °C" : "", go: h.go("health") } ];
        case "devices": return [
            { label: qsTr("Connected"), value: Sys.btAdapter ? String(h.bt) : "", note: h.bt > 0 ? (Sys.btMine || []).filter(function (d) { return d && d.connected; }).map(function (d) { return Sys.btLabel(d); }).slice(0, 2).join(", ") : Sys.btOn ? qsTr("Nothing connected") : qsTr("Bluetooth is off"), go: h.go("bluetooth") },
            { label: qsTr("Lowest battery"), value: h.low ? String(Math.round(h.low.battery * 100)) : "", unit: "%", frac: h.low ? h.low.battery : 0, hot: h.low !== null && h.low.battery <= 0.15, hotText: qsTr("LOW"), note: h.low ? Sys.btLabel(h.low) : qsTr("No device reports one"), go: h.go("bluetooth") },
            { label: qsTr("Keyboard"), value: HyprApply.kbLayout.toUpperCase(), note: qsTr("%1 keys a second").arg(SettingsStore.numberValue("kb_repeat_rate", 25)), go: h.go("keyboard") } ];
        case "network": return [
            { label: qsTr("Connected to"), value: h.live ? h.live.netLine : "", words: true, note: Sys.hasWifi && Sys.wifiOn ? qsTr("Wi-Fi is on") : Sys.netKind === "wired" ? qsTr("By cable") : qsTr("Wi-Fi is off"), go: h.go("network") },
            { label: qsTr("Signal"), value: Sys.wifiOn && Sys.netWifiQual >= 0 ? String(Math.min(100, Math.round(Sys.netWifiQual / 0.7))) : "", unit: "%", frac: Sys.wifiOn && Sys.netWifiQual >= 0 ? Math.min(1, Sys.netWifiQual / 70) : 0,
              note: !Sys.wifiOn ? qsTr("Wi-Fi is off") : Sys.netWifiQual >= 0 ? (Sys.netWifiQual >= 49 ? qsTr("Strong") : Sys.netWifiQual >= 28 ? qsTr("Fair") : qsTr("Weak")) : qsTr("Not reported"), go: h.go("network") },
            { label: qsTr("Airplane mode"), value: NetWatch.airplaneOn ? qsTr("On") : qsTr("Off"), words: true, note: NetWatch.airplaneOn ? qsTr("The radios are silent") : qsTr("The radios may speak"), go: h.go("network") } ];
        case "personal": return [
            { label: qsTr("Look"), value: h.live ? h.live.of("appearance") : "", note: qsTr("White is the only light"), go: h.go("appearance") },
            { label: qsTr("Sky"), value: h.live ? h.live.of("wallpaper") : "", note: qsTr("Behind your windows"), go: h.go("wallpaper") },
            { label: qsTr("Text size"), value: String(Math.round(100 * SettingsStore.numberValue("font_scale", 1))), unit: "%", note: SettingsStore.stringValue("ui_font_family", "Inter"), go: h.go("fonts") } ];
        case "apps": return [
            { label: qsTr("Installed"), value: String(DesktopEntries.applications ? DesktopEntries.applications.values.filter(function (a) { return a && !a.noDisplay; }).length : 0), note: qsTr("in the Start menu"), go: h.go("apps") },
            { label: qsTr("Updates"), value: UpdateWatch.checkedAt > 0 || UpdateWatch.count > 0 ? String(UpdateWatch.count) : "", note: UpdateWatch.count > 0 ? qsTr("waiting to install") : UpdateWatch.checkedAt > 0 ? qsTr("Up to date") : qsTr("Not checked yet"), go: h.go("updates") } ];
        case "accounts": return [
            { label: qsTr("Signed in"), value: String(h.facts.user || ""), note: h.facts.admin === "yes" ? qsTr("Administrator") : qsTr("Standard account"), go: h.go("account") },
            { label: qsTr("This computer"), value: String(h.facts.host || ""), note: String(h.facts.model || ""), go: h.go("account") } ];
        case "time": return [
            { label: qsTr("Now"), value: h.live ? Qt.formatTime(h.live.now, SettingsStore.boolValue("clock_24h", false) ? "HH:mm" : "h:mm") : "", unit: SettingsStore.boolValue("clock_24h", false) ? "" : Qt.formatTime(h.live ? h.live.now : new Date(), "AP"), note: Qt.formatDate(h.live ? h.live.now : new Date(), "dddd, d MMMM"), go: h.go("datetime") },
            { label: qsTr("Language"), value: Qt.locale().nativeLanguageName, note: Qt.locale().nativeTerritoryName !== undefined ? Qt.locale().nativeTerritoryName : Qt.locale().name, go: h.go("language") },
            { label: qsTr("Week starts"), value: Qt.locale().standaloneDayName(Qt.locale().firstDayOfWeek), note: qsTr("From your region"), go: h.go("language") } ];
        case "privacy": return [
            { label: qsTr("Firewall"), value: h.protSays(h.facts.fwKnown, h.facts.fw, qsTr("Off")), hot: h.facts.prot && h.facts.fwKnown && !h.facts.fw, note: h.protNote(h.facts.fwKnown, h.facts.fw, qsTr("Blocks what you did not ask for"), qsTr("Inbound is open")), go: h.go("firewall") },
            { label: qsTr("Encryption"), value: h.protSays(h.facts.encKnown, h.facts.enc, qsTr("None")), note: h.protNote(h.facts.encKnown, h.facts.enc, qsTr("An encrypted volume is in use"), qsTr("No encrypted volume")), go: h.go("security") },
            { label: qsTr("Secure Boot"), value: h.protSays(h.facts.sbKnown, h.facts.sb, qsTr("Off")), note: h.protNote(h.facts.sbKnown, h.facts.sb, qsTr("Only signed systems start"), qsTr("Any system can start")), go: h.go("secboot") } ];
        case "updates": return [
            { label: qsTr("Waiting"), value: UpdateWatch.checkedAt > 0 || UpdateWatch.count > 0 ? String(UpdateWatch.count) : "", note: UpdateWatch.count === 1 ? qsTr("update to install") : qsTr("updates to install"), go: h.go("updates") },
            { label: qsTr("Last check"), value: UpdateWatch.checkedAt > 0 ? UpdateWatch.checkedLabel : qsTr("Never"), note: qsTr("Checks by itself"), go: h.go("updates") },
            { label: qsTr("Restart"), value: UpdateWatch.restartNeeded ? qsTr("Needed") : qsTr("Not needed"), hot: UpdateWatch.restartNeeded, note: UpdateWatch.restartNeeded ? UpdateWatch.restartWhat : qsTr("Everything new is in use"), go: h.go("updates") } ];
        case "about": return [
            { label: qsTr("Processor"), value: String(h.facts.cpu || "").replace(/ with .*$| w\/.*$/, "").replace(/\((R|TM)\)/g, ""), note: qsTr("%1% in use").arg(Sys.cpuPercent), go: h.go("hardware") },
            { label: qsTr("Memory"), usage: true, value: String(h.facts.mem || "").replace(/ GiB$/, ""), unit: "GiB", frac: Sys.memPercent / 100, note: qsTr("%1% in use").arg(Sys.memPercent), go: h.go("hardware") },
            { label: qsTr("Up for"), value: Sys.uptimeText, note: String(h.facts.kernel || ""), go: h.go("about") } ];
        case "developer": return [
            { label: qsTr("Processor"), value: String(Sys.cpuPercent), unit: "%", spark: Sys.histCpu, sparkMax: 100, note: Sys.cpuTempC > 0 ? Sys.cpuTempC + " °C" : "", go: h.go("services") },
            { label: qsTr("Memory"), usage: true, value: String(Sys.memPercent), unit: "%", spark: Sys.histMem, sparkMax: 100, note: Sys.memText, go: h.go("services") } ];
        }
        return [];
    }
}
