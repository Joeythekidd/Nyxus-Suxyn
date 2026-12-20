pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Media. Does not touch tape or MediaCrest.
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Media")
    blurb: qsTr("Auto mixes, resume and repeat for the Media app.")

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
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "play"; artState: ({ v: page.trackFrac >= 0 ? Math.round(page.trackFrac * 50) / 50 : -1, on: Sys.playerHasTrack })
        heroTitle: Sys.playerHasTrack ? Sys.playerTitle : qsTr("Nothing is playing")
        heroSub: Sys.playerHasTrack ? (Sys.playerArtist !== "" ? Sys.playerArtist : qsTr("Artist not given")) : qsTr("Start something in Media and it shows here and on the bar")
        heroReads: [
            { label: qsTr("Played"), value: page.trackFrac >= 0 ? String(Math.round(page.trackFrac * 100)) : "", unit: "%", frac: page.trackFrac, note: page.trackFrac >= 0 ? qsTr("of this track") : qsTr("no track position") },
            { label: qsTr("Mixes"), value: SettingsStore.value("app_media_auto_mixes", true) ? qsTr("On") : qsTr("Off"), note: SettingsStore.value("app_media_auto_mixes", true) ? qsTr("made from what you play") : qsTr("only your own lists") },
            { label: qsTr("Resume"), value: SettingsStore.value("app_media_resume", true) ? qsTr("On") : qsTr("Off"), note: SettingsStore.value("app_media_resume", true) ? qsTr("starts where you stopped") : qsTr("starts from the top") } ]
        heroActions: Component { Flow { spacing: 8; SetButton { text: qsTr("Open Media"); icon: "music"; primary: true; onClicked: Bus.openMedia() } } }
        label: qsTr("Library")
        // the row is the APP (batch 5: its title was the playing track and its disc the apps grid);
        // what is playing is its caption
        icon: "music"
        headline: qsTr("Media")
        subtitle: Sys.playerHasTrack
                  ? qsTr("Now playing: %1").arg(Sys.playerTitle + (Sys.playerArtist !== "" ? " · " + Sys.playerArtist : ""))
                  : qsTr("Nothing is playing")
        status: SettingsStore.value("app_media_auto_mixes", true) ? qsTr("Auto mixes on") : qsTr("Auto mixes off")
        level: -1
        live: Sys.playerHasTrack ? Sys.playerTitle + (Sys.playerArtist !== "" ? " · " + Sys.playerArtist : "") : qsTr("nothing playing")
        // live: how far into the playing track (ring); absent when no player reports a position
        ringFrac: page.trackFrac
        ringValue: page.trackFrac >= 0 ? String(Math.round(page.trackFrac * 100)) : ""
        ringUnit: page.trackFrac >= 0 ? qsTr("% played") : ""
        readouts: [
            { label: qsTr("Mixes"), value: SettingsStore.value("app_media_auto_mixes", true) ? qsTr("On") : qsTr("Off") },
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
            sub: qsTr("Makes mixes like Recently Added and by genre")
            SetSwitch { key: "app_media_auto_mixes"; defaultValue: true }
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
        keys: ["app_media_auto_mixes", "app_media_resume", "app_media_repeat"]
    }
}
