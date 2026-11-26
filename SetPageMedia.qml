pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Media. Does not touch tape or MediaCrest.
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Media")
    blurb: qsTr("Library order, auto mixes, resume. No visualizer. The bar crest is not this page.")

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
        status: SettingsStore.value("app_media_auto_mixes", true) ? qsTr("Auto mixes on") : qsTr("Auto mixes off")
        level: SettingsStore.value("app_media_auto_mixes", true) ? 0 : -1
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
            title: qsTr("Auto mixes")
            sub: qsTr("Build Recently Added, Kept, A–Z, and genre mixes from this library")
            SetSwitch { key: "app_media_auto_mixes"; defaultValue: true }
        }
        SetRow {
            title: qsTr("Resume where playback stopped")
            sub: qsTr("Seeks back to the saved spot when the same track opens at the start")
            SetSwitch { key: "app_media_resume"; defaultValue: true }
        }
        SetRow {
            title: qsTr("Repeat")
            sub: qsTr("Applied to the playing source as MPRIS LoopStatus")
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
