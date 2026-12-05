pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Media. Does not touch tape or MediaCrest.
import Quickshell
import Quickshell.Io
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Media")
    blurb: qsTr("Auto mixes, resume and repeat for the Media app.")

    // set-coverage-1205: AUTO MIXES IS THE MEDIA APP'S OWN SWITCH. It used to write `app_media_auto_mixes`, a key
    // nothing reads (the switch did nothing). The app keeps the real answer in ~/.config/nyxus/media.json
    // (`auto_mixes`, written by media-io.py `auto on|off`); this row reads that file and asks media-io to change it,
    // so Settings and the app's own menu are one switch. Turning it OFF removes the made "Auto · …" mixes (your
    // music is not touched), so, like the app, it asks first.
    readonly property string mediaCfgPath: Quickshell.env("HOME") + "/.config/nyxus/media.json"
    property bool autoMixes: true
    property bool autoAsk: false
    property string autoNote: ""
    function readCfg() {
        var t = String(mediaCfg.text() || "");
        var on = true;
        try { var j = JSON.parse(t); if (j && j.auto_mixes === false) on = false; } catch (e) { on = true; }
        page.autoMixes = on;
    }
    FileView {
        id: mediaCfg
        path: page.mediaCfgPath
        watchChanges: true
        printErrors: false
        onLoaded: page.readCfg()
        onLoadFailed: page.autoMixes = true          // no file yet: the app's default is on
        onFileChanged: mediaCfg.reload()
    }
    Process {
        id: autoProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var ok = false;
                try { ok = JSON.parse(String(this.text)).ok === true; } catch (e) { ok = false; }
                page.autoNote = ok ? "" : qsTr("Media could not change this. Try again from the Media app.");
                mediaCfg.reload();
            }
        }
    }
    function setAuto(on) {
        page.autoAsk = false;
        page.autoNote = "";
        autoProc.command = ["python3", Quickshell.shellPath("media-io.py"), "auto", on ? "on" : "off"];
        autoProc.running = true;
    }

    // progress of the playing MPRIS track; MPRIS does not push position, so poke it each second
    property real _posTick: 0
    readonly property real trackFrac: {
        page._posTick;
        var p = Sys.player;
        if (!Sys.playerHasTrack || !p || !p.positionSupported || !p.lengthSupported || !(p.length > 0))
            return -1;
        return Math.max(0, Math.min(1, p.position / p.length));
    }
    Timer {
        interval: 1000; repeat: true
        running: Sys.playerPlaying
        onTriggered: { if (Sys.player) Sys.player.positionChanged(); page._posTick += 1; }
    }

    SetInstGeneric {
        label: qsTr("Library")
        // the row is the APP (batch 5: its title was the playing track and its disc the apps grid);
        // what is playing is its caption
        icon: "music"
        headline: qsTr("Media")
        subtitle: Sys.playerHasTrack
                  ? qsTr("Now playing: %1").arg(Sys.playerTitle + (Sys.playerArtist !== "" ? " · " + Sys.playerArtist : ""))
                  : qsTr("Nothing is playing")
        status: page.autoMixes ? qsTr("Auto mixes on") : qsTr("Auto mixes off")
        level: -1
        live: Sys.playerHasTrack ? Sys.playerTitle + (Sys.playerArtist !== "" ? " · " + Sys.playerArtist : "") : qsTr("nothing playing")
        // live: how far into the playing track (ring); absent when no player reports a position
        ringFrac: page.trackFrac
        ringValue: page.trackFrac >= 0 ? String(Math.round(page.trackFrac * 100)) : ""
        ringUnit: page.trackFrac >= 0 ? qsTr("% played") : ""
        readouts: [
            { label: qsTr("Mixes"), value: page.autoMixes ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Resume"), value: SettingsStore.value("app_media_resume", true) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Repeat"), value: String(SettingsStore.value("app_media_repeat", "Off")) }
        ]
    }

    SetCard {
        heading: qsTr("Library")
        tone: page.tone
        SetRow {
            icon: "music"
            title: qsTr("Auto mixes")
            sub: page.autoNote !== "" ? page.autoNote
                 : qsTr("Makes mixes like Recently Added and by genre · the same switch as in the Media app")
            SetSwitch {
                checked: page.autoMixes && !page.autoAsk
                pending: autoProc.running
                failed: page.autoNote !== ""
                onToggled: function (value) { if (value) page.setAuto(true); else page.autoAsk = true; }
            }
        }
        // Turning it off removes the made mixes, so it asks, as the app does. Nothing is removed until this is pressed.
        SetRow {
            visible: page.autoAsk
            icon: "warn"
            title: qsTr("Turn off automatic mixes?")
            sub: qsTr("The mixes Media made for you (named \"Auto · …\") are removed from your mixes list. Your music files are not touched. Turning this back on makes them again.")
            Row {
                spacing: Theme.s4
                SetButton {
                    text: qsTr("Keep them")
                    onClicked: page.autoAsk = false
                }
                SetButton {
                    text: qsTr("Turn off and remove them")
                    danger: true
                    confirmText: qsTr("Remove the Auto mixes")
                    onClicked: page.setAuto(false)
                }
            }
        }
        SetRow {
            icon: "play"
            title: qsTr("Resume where playback stopped")
            sub: qsTr("Picks a track up from where you left off")
            SetSwitch { key: "app_media_resume"; defaultValue: true }
        }
        SetRow {
            icon: "refresh"
            title: qsTr("Repeat")
            sub: qsTr("Off, all tracks or one track on repeat")
            SetChoice {
                key: "app_media_repeat"
                defaultValue: "Off"
                options: ["Off", "All", "One"]
            }
        }
    }

    SetResetRow {
        what: qsTr("Media")
        keys: ["app_media_resume", "app_media_repeat"]
    }
}
