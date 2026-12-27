pragma Singleton
// LookIcons: where an APP icon comes from, by look (redesign build phase, 2026-11-28).
//
// Owner, 2026-11-28: "Icons must follow the active theme. The Start pinned plates... are hard-coded
// glacier blue/violet. On Magma (MSI) they must use the Magma accent tokens; on Glacier, glacier."
//
// The house app icons exist twice: NYXUS-Dark (glacier) and the NYXUS-Magma overlay (TRK-4212:
// the first-party app icons recoloured from the Magma tokens; it inherits NYXUS-Dark for the
// rest). The look already switches the GTK icon theme between the two (Prefs.applyHyprLook), but
// this shell asked `Quickshell.iconPath`, which answers from the icon theme the shell PROCESS
// started with, so the Start menu showed the glacier plates in both looks. This answers by look:
// on Magma, a name the Magma overlay draws comes from the overlay.
// 2026-12-22 (T-0121): nyxus-4k is the default app-icon set. A name it draws comes from its own files in
// every look; on Magma the Magma overlay still comes first. A name neither draws comes from the icon provider.
// WHY IT LISTS A DIRECTORY (lane 1, 2026-11-28, for the icon-by-path ledger): this IS the shared app-tier
// lookup. The paths below are the folders of two house themes (the Magma overlay and nyxus-4k), read once
// to know which names they draw; nothing here draws an icon from another family, and no caller names a file itself.
// 2026-12-23 (T-0133): the bar, Start, Control Center and Files draw nyxus-4k. Three things were added for them:
//   own(name) / fit(url, size)   the file of a name whose art carries its own body (an app or device plate, a folder, a
//                                sheet) and where it goes in a tile; the tile (MatteTile) and its mirror (TileFall) both
//                                ask here, so the two cannot disagree;
//   sign(name) / signFor(house)  the outline of a one-colour twin, to be filled in the ink of the surface it stands on;
//   a cold-start answer          which copy of the theme is installed is read at once (index.theme), and what it draws
//                                is the `drawn` table below, so a name is right in the first frame and does not change
//                                when the folder listing arrives a moment later (no second load of the same picture).
// Round 2, the same day: ownTile(name) is own() for the bar and Start (an app or a device only: a folder or a sheet as
// an app's icon keeps the house plate); plateSvg / inked / houseApp are the house tile's own drawing, moved here from
// MatteTile so the bar's mirror can draw the same picture when a theme file is missing or will not load; and on the
// Magma look own, ownTile and every sign answer "nothing", so Magma is drawn exactly as it was before T-0133.
// 2026-12-23 (T-0171): the rest of the shell draws its things from here too. Added at the end of this file:
//   fileEntry(name) / fileArt(name)   a file known only by its name (Start's recent files, a clipboard entry, an
//                                attachment) as the entry Files would list, and its picture;
//   placeName(word)              the theme's name for a place by the word the shell calls it ("Home", "Trash");
//   Art                          the one small part that shows such a picture in a row; `drawn` tells the caller
//                                whether to keep its own line mark (another look, "White app icons", no drawing).
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Shapes

Singleton {
    id: li
    // name -> file URL, for every icon the Magma overlay draws (a user's own overlay wins)
    property var magma: ({})
    // name -> file URL, for every icon nyxus-4k draws (same rule: a user's own copy wins)
    property var nyxus4k: ({})
    property bool listed: false
    // T-0171: the names of the browsers. The older theme this one inherits draws a grey globe under them, and an icon
    // theme is asked before the program's own files, so Chromium and Chrome showed as that globe on every tile.
    // A look that draws them itself comes first: Magma does, and since T-0212 nyxus-4k does too, in white, for
    // chromium, chromium-browser and google-chrome. For a name neither draws (Chrome's stable, beta and unstable
    // names) the program's own picture, the largest it installed, is the answer, and never the globe.
    readonly property var brandNames: ["chromium", "chromium-browser", "google-chrome", "google-chrome-stable", "google-chrome-beta", "google-chrome-unstable"]
    property var brand: ({})
    readonly property var dirs: [Quickshell.env("HOME") + "/.local/share/icons/NYXUS-Magma/scalable/apps",
                                 "/usr/share/icons/NYXUS-Magma/scalable/apps"]
    // the folders nyxus-4k's index.theme declares, the user's copy before the system one
    readonly property var dirs4k: {
        var out = [], subs = ["scalable/apps", "scalable/places", "scalable/devices", "scalable/status",
                              "scalable/actions", "scalable/mimetypes", "symbolic/status", "symbolic/actions"];
        var roots = [Quickshell.env("HOME") + "/.local/share/icons/nyxus-4k", "/usr/share/icons/nyxus-4k"];
        for (var r = 0; r < roots.length; r++)
            for (var i = 0; i < subs.length; i++) out.push(roots[r] + "/" + subs[i]);
        return out;
    }
    // T-0133 cold start: the copy of nyxus-4k that is installed, the user's before the system one ("" = neither).
    // A blocking read of one small file each, done once, the first time an icon is asked for.
    readonly property var roots4k: [Quickshell.env("HOME") + "/.local/share/icons/nyxus-4k", "/usr/share/icons/nyxus-4k"]
    FileView { id: homeIndex; path: li.roots4k[0] + "/index.theme"; blockLoading: true; printErrors: false; watchChanges: false }
    FileView { id: sysIndex; path: li.roots4k[1] + "/index.theme"; blockLoading: true; printErrors: false; watchChanges: false }
    function _there(fv) {
        try { return String(fv.text()).indexOf("[Icon Theme]") >= 0; } catch (e) { return false; }
    }
    // set once as this object is made (before its first caller gets an answer); not a binding: the read itself
    // changes the reader's state, and a binding on it would be told it loops
    property string root4k: ""
    Component.onCompleted: li.root4k = li._there(homeIndex) ? li.roots4k[0] : li._there(sysIndex) ? li.roots4k[1] : ""
    // name -> the folder that draws it, the folders in the order they are listed (the first one wins, as in the listing)
    readonly property var where: {
        var w = {};
        for (var sub in li.drawn) {
            var names = String(li.drawn[sub]).split(" ");
            for (var i = 0; i < names.length; i++) if (names[i] !== "" && w[names[i]] === undefined) w[names[i]] = sub;
        }
        return w;
    }
    // T0133:TABLES:BEGIN
    // Made from icons/nyxus-4k by tests/test_t0133_icon_tables.py --write; that test holds it to the files.
    readonly property var drawn: ({
        "scalable/apps": "accessories-calculator accessories-camera accessories-text-editor applets-screenshooter chromium chromium-browser document-viewer file-manager google-chrome help-browser image-viewer internet-mail internet-web-browser mail-client multimedia-audio-player multimedia-video-player nyxus-archive nyxus-backup nyxus-browser nyxus-calculator nyxus-calendar nyxus-camera nyxus-clipboard nyxus-clock nyxus-condition nyxus-control nyxus-control-hub nyxus-editor nyxus-files nyxus-fonts nyxus-help nyxus-launcher nyxus-mail nyxus-media nyxus-music nyxus-notes nyxus-phone nyxus-reader nyxus-screenshot nyxus-settings nyxus-shield nyxus-store nyxus-sysmon nyxus-sysmon-gtk nyxus-terminal nyxus-updates nyxus-viewer nyxus-weather office-calendar preferences-desktop preferences-desktop-font preferences-system system-file-manager system-help system-software-install system-software-update terminal text-editor utilities-file-archiver utilities-system-monitor utilities-terminal web-browser x-office-calendar",
        "scalable/places": "folder folder-cloud folder-code folder-documents folder-download folder-downloads folder-games folder-image folder-locked folder-music folder-open folder-pictures folder-projects folder-public folder-publicshare folder-recent folder-remote folder-sound folder-starred folder-templates folder-vault folder-video folder-videos inode-directory network-server network-workgroup user-bookmarks user-desktop user-home user-trash user-trash-full",
        "scalable/devices": "audio-card audio-headphones audio-headset audio-input-microphone audio-speakers battery camera camera-photo camera-video camera-web computer computer-laptop display drive-harddisk drive-harddisk-solidstate drive-harddisk-system drive-harddisk-usb drive-optical drive-removable-media drive-removable-media-usb input-keyboard input-mouse input-tablet input-touchpad media-flash media-flash-sd-mmc media-optical media-removable microphone network-wired network-wireless phone printer smartphone tv video-display video-television",
        "scalable/status": "audio-volume-high audio-volume-low audio-volume-medium audio-volume-muted battery-caution battery-charging battery-empty battery-full battery-full-charging battery-good battery-level-0 battery-level-0-charging battery-level-10 battery-level-10-charging battery-level-100 battery-level-100-charging battery-level-20 battery-level-20-charging battery-level-30 battery-level-30-charging battery-level-40 battery-level-40-charging battery-level-50 battery-level-50-charging battery-level-60 battery-level-60-charging battery-level-70 battery-level-70-charging battery-level-80 battery-level-80-charging battery-level-90 battery-level-90-charging battery-low bluetooth-active bluetooth-disabled display-brightness microphone-sensitivity-high microphone-sensitivity-muted network-wireless-disabled network-wireless-disconnected network-wireless-offline network-wireless-signal-excellent network-wireless-signal-good network-wireless-signal-none network-wireless-signal-ok network-wireless-signal-weak notification-disabled notifications notifications-disabled preferences-system-notifications security-high security-low security-medium weather-clear weather-clear-night weather-clouds weather-clouds-night weather-few-clouds weather-few-clouds-night weather-fog weather-mist weather-overcast weather-severe-alert weather-showers weather-showers-scattered weather-snow weather-snow-scattered weather-storm weather-windy",
        "scalable/actions": "dialog-error dialog-warning document-save edit-copy edit-delete edit-find emblem-default emblem-ok media-playback-pause media-playback-start media-skip-backward media-skip-forward system-lock-screen system-log-out system-reboot system-search system-shutdown system-suspend view-refresh",
        "scalable/mimetypes": "application-epub+zip application-gzip application-javascript application-json application-msword application-octet-stream application-pdf application-rtf application-vnd.debian.binary-package application-vnd.ms-excel application-vnd.ms-powerpoint application-vnd.oasis.opendocument.presentation application-vnd.oasis.opendocument.spreadsheet application-vnd.oasis.opendocument.text application-vnd.openxmlformats-officedocument.presentationml.presentation application-vnd.openxmlformats-officedocument.spreadsheetml.sheet application-vnd.openxmlformats-officedocument.wordprocessingml.document application-vnd.rar application-x-7z-compressed application-x-archive application-x-bzip-compressed-tar application-x-cd-image application-x-compressed-tar application-x-deb application-x-executable application-x-iso9660-image application-x-mobipocket-ebook application-x-rar application-x-raw-disk-image application-x-rpm application-x-shellscript application-x-tar application-x-xz-compressed-tar application-x-zerosize application-x-zstd-compressed-tar application-zip audio-flac audio-mp4 audio-mpeg audio-x-flac audio-x-generic audio-x-vorbis+ogg audio-x-wav font-ttf font-x-generic image-gif image-jpeg image-png image-svg+xml image-webp image-x-generic package-x-generic text-css text-csv text-html text-javascript text-markdown text-plain text-x-c++hdr text-x-c++src text-x-chdr text-x-csrc text-x-generic text-x-markdown text-x-python text-x-script unknown video-mp4 video-quicktime video-webm video-x-generic video-x-matroska video-x-msvideo x-office-address-book x-office-document x-office-presentation x-office-spreadsheet",
        "symbolic/status": "audio-volume-high-symbolic audio-volume-low-symbolic audio-volume-medium-symbolic audio-volume-muted-symbolic battery-caution-symbolic battery-charging-symbolic battery-empty-symbolic battery-full-charging-symbolic battery-full-symbolic battery-good-symbolic battery-level-0-charging-symbolic battery-level-0-symbolic battery-level-10-charging-symbolic battery-level-10-symbolic battery-level-100-charging-symbolic battery-level-100-symbolic battery-level-20-charging-symbolic battery-level-20-symbolic battery-level-30-charging-symbolic battery-level-30-symbolic battery-level-40-charging-symbolic battery-level-40-symbolic battery-level-50-charging-symbolic battery-level-50-symbolic battery-level-60-charging-symbolic battery-level-60-symbolic battery-level-70-charging-symbolic battery-level-70-symbolic battery-level-80-charging-symbolic battery-level-80-symbolic battery-level-90-charging-symbolic battery-level-90-symbolic battery-low-symbolic bluetooth-active-symbolic bluetooth-disabled-symbolic display-brightness-symbolic microphone-sensitivity-high-symbolic microphone-sensitivity-muted-symbolic network-wireless-disabled-symbolic network-wireless-disconnected-symbolic network-wireless-offline-symbolic network-wireless-signal-excellent-symbolic network-wireless-signal-good-symbolic network-wireless-signal-none-symbolic network-wireless-signal-ok-symbolic network-wireless-signal-weak-symbolic notification-disabled-symbolic notifications-disabled-symbolic notifications-symbolic preferences-system-notifications-symbolic security-high-symbolic security-low-symbolic security-medium-symbolic weather-clear-night-symbolic weather-clear-symbolic weather-clouds-night-symbolic weather-clouds-symbolic weather-few-clouds-night-symbolic weather-few-clouds-symbolic weather-fog-symbolic weather-mist-symbolic weather-overcast-symbolic weather-severe-alert-symbolic weather-showers-scattered-symbolic weather-showers-symbolic weather-snow-scattered-symbolic weather-snow-symbolic weather-storm-symbolic weather-windy-symbolic",
        "symbolic/actions": "dialog-error-symbolic dialog-warning-symbolic document-save-symbolic edit-copy-symbolic edit-delete-symbolic edit-find-symbolic emblem-default-symbolic emblem-ok-symbolic media-playback-pause-symbolic media-playback-start-symbolic media-skip-backward-symbolic media-skip-forward-symbolic system-lock-screen-symbolic system-log-out-symbolic system-reboot-symbolic system-search-symbolic system-shutdown-symbolic system-suspend-symbolic view-refresh-symbolic"
    })
    readonly property var signAlias: ({"battery-caution": "battery-level-20", "battery-empty": "battery-level-0", "battery-full": "battery-level-100", "battery-full-charging": "battery-charging", "battery-good": "battery-level-80", "battery-low": "battery-level-40", "edit-find": "system-search", "emblem-default": "emblem-ok", "network-wireless-disconnected": "network-wireless-offline", "notification-disabled": "notifications-disabled", "preferences-system-notifications": "notifications", "weather-clouds": "weather-overcast", "weather-clouds-night": "weather-few-clouds-night", "weather-mist": "weather-fog", "weather-showers-scattered": "weather-showers", "weather-snow-scattered": "weather-snow"})
    readonly property var signs: ({
        "audio-volume-high": [["M8 24h8l10.5-9.6A1.5 1.5 0 0 1 29 15.5v33a1.5 1.5 0 0 1-2.5 1.1L16 40H8a2 2 0 0 1-2-2V26a2 2 0 0 1 2-2z M36.22 41.2A13.75 13.75 0 0 0 36.22 22.8A2.75 2.75 0 0 0 32.13 26.48A8.25 8.25 0 0 1 32.13 37.52A2.75 2.75 0 0 0 36.22 41.2Z M43.28 47.56A23.25 23.25 0 0 0 43.28 16.44A2.75 2.75 0 0 0 39.19 20.12A17.75 17.75 0 0 1 39.19 43.88A2.75 2.75 0 0 0 43.28 47.56Z M50.34 53.91A32.75 32.75 0 0 0 50.34 10.09A2.75 2.75 0 0 0 46.25 13.77A27.25 27.25 0 0 1 46.25 50.23A2.75 2.75 0 0 0 50.34 53.91Z", 1, false]],
        "audio-volume-low": [["M8 24h8l10.5-9.6A1.5 1.5 0 0 1 29 15.5v33a1.5 1.5 0 0 1-2.5 1.1L16 40H8a2 2 0 0 1-2-2V26a2 2 0 0 1 2-2z M36.22 41.2A13.75 13.75 0 0 0 36.22 22.8A2.75 2.75 0 0 0 32.13 26.48A8.25 8.25 0 0 1 32.13 37.52A2.75 2.75 0 0 0 36.22 41.2Z", 1, false], ["M43.28 47.56A23.25 23.25 0 0 0 43.28 16.44A2.75 2.75 0 0 0 39.19 20.12A17.75 17.75 0 0 1 39.19 43.88A2.75 2.75 0 0 0 43.28 47.56Z M50.34 53.91A32.75 32.75 0 0 0 50.34 10.09A2.75 2.75 0 0 0 46.25 13.77A27.25 27.25 0 0 1 46.25 50.23A2.75 2.75 0 0 0 50.34 53.91Z", 0.24, false]],
        "audio-volume-medium": [["M8 24h8l10.5-9.6A1.5 1.5 0 0 1 29 15.5v33a1.5 1.5 0 0 1-2.5 1.1L16 40H8a2 2 0 0 1-2-2V26a2 2 0 0 1 2-2z M36.22 41.2A13.75 13.75 0 0 0 36.22 22.8A2.75 2.75 0 0 0 32.13 26.48A8.25 8.25 0 0 1 32.13 37.52A2.75 2.75 0 0 0 36.22 41.2Z M43.28 47.56A23.25 23.25 0 0 0 43.28 16.44A2.75 2.75 0 0 0 39.19 20.12A17.75 17.75 0 0 1 39.19 43.88A2.75 2.75 0 0 0 43.28 47.56Z", 1, false], ["M50.34 53.91A32.75 32.75 0 0 0 50.34 10.09A2.75 2.75 0 0 0 46.25 13.77A27.25 27.25 0 0 1 46.25 50.23A2.75 2.75 0 0 0 50.34 53.91Z", 0.24, false]],
        "audio-volume-muted": [["M8 24h8l10.5-9.6A1.5 1.5 0 0 1 29 15.5v33a1.5 1.5 0 0 1-2.5 1.1L16 40H8a2 2 0 0 1-2-2V26a2 2 0 0 1 2-2z M36.22 41.2A13.75 13.75 0 0 0 36.22 22.8A2.75 2.75 0 0 0 32.13 26.48A8.25 8.25 0 0 1 32.13 37.52A2.75 2.75 0 0 0 36.22 41.2Z", 0.42, false], ["M7.56 12.44L50.56 55.44A2.75 2.75 0 0 0 54.44 51.56L11.44 8.56A2.75 2.75 0 0 0 7.56 12.44Z", 1, false]],
        "battery-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M32 23.5L22.5 33.2L28 33.2L25.5 40.5L35.5 30.8L30 30.8Z", 1, false]],
        "battery-level-0": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M26.5 26.5L26.5 33A2 2 0 0 0 30.5 33L30.5 26.5A2 2 0 0 0 26.5 26.5ZM26.3 38.2a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0 -4.4 0Z", 1, false]],
        "battery-level-0-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M31.1 22.4L22.9 33.4L27.7 33.4L25.5 41.6L34.1 30.6L29.3 30.6Z", 1, true]],
        "battery-level-10": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M12.75 25A1.75 1.75 0 0 0 11 26.75V37.25A1.75 1.75 0 0 0 12.75 39H12.75A1.75 1.75 0 0 0 14.5 37.25V26.75A1.75 1.75 0 0 0 12.75 25Z", 1, false]],
        "battery-level-10-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M12.75 25A1.75 1.75 0 0 0 11 26.75V37.25A1.75 1.75 0 0 0 12.75 39H12.75A1.75 1.75 0 0 0 14.5 37.25V26.75A1.75 1.75 0 0 0 12.75 25Z M32.85 22.4L24.65 33.4L29.45 33.4L27.25 41.6L35.85 30.6L31.05 30.6Z", 1, true]],
        "battery-level-100": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H43A3 3 0 0 0 46 36V28A3 3 0 0 0 43 25Z", 1, false]],
        "battery-level-100-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H43A3 3 0 0 0 46 36V28A3 3 0 0 0 43 25Z M31.1 22.4L22.9 33.4L27.7 33.4L25.5 41.6L34.1 30.6L29.3 30.6Z", 1, true]],
        "battery-level-20": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H15A3 3 0 0 0 18 36V28A3 3 0 0 0 15 25Z", 1, false]],
        "battery-level-20-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H15A3 3 0 0 0 18 36V28A3 3 0 0 0 15 25Z M34.6 22.4L26.4 33.4L31.2 33.4L29 41.6L37.6 30.6L32.8 30.6Z", 1, true]],
        "battery-level-30": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H18.5A3 3 0 0 0 21.5 36V28A3 3 0 0 0 18.5 25Z", 1, false]],
        "battery-level-30-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H18.5A3 3 0 0 0 21.5 36V28A3 3 0 0 0 18.5 25Z M36.35 22.4L28.15 33.4L32.95 33.4L30.75 41.6L39.35 30.6L34.55 30.6Z", 1, true]],
        "battery-level-40": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H22A3 3 0 0 0 25 36V28A3 3 0 0 0 22 25Z", 1, false]],
        "battery-level-40-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H22A3 3 0 0 0 25 36V28A3 3 0 0 0 22 25Z M38.1 22.4L29.9 33.4L34.7 33.4L32.5 41.6L41.1 30.6L36.3 30.6Z", 1, true]],
        "battery-level-50": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H25.5A3 3 0 0 0 28.5 36V28A3 3 0 0 0 25.5 25Z", 1, false]],
        "battery-level-50-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H25.5A3 3 0 0 0 28.5 36V28A3 3 0 0 0 25.5 25Z M22.35 22.4L14.15 33.4L18.95 33.4L16.75 41.6L25.35 30.6L20.55 30.6Z", 1, true]],
        "battery-level-60": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H29A3 3 0 0 0 32 36V28A3 3 0 0 0 29 25Z", 1, false]],
        "battery-level-60-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H29A3 3 0 0 0 32 36V28A3 3 0 0 0 29 25Z M24.1 22.4L15.9 33.4L20.7 33.4L18.5 41.6L27.1 30.6L22.3 30.6Z", 1, true]],
        "battery-level-70": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H32.5A3 3 0 0 0 35.5 36V28A3 3 0 0 0 32.5 25Z", 1, false]],
        "battery-level-70-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H32.5A3 3 0 0 0 35.5 36V28A3 3 0 0 0 32.5 25Z M25.85 22.4L17.65 33.4L22.45 33.4L20.25 41.6L28.85 30.6L24.05 30.6Z", 1, true]],
        "battery-level-80": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H36A3 3 0 0 0 39 36V28A3 3 0 0 0 36 25Z", 1, false]],
        "battery-level-80-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H36A3 3 0 0 0 39 36V28A3 3 0 0 0 36 25Z M27.6 22.4L19.4 33.4L24.2 33.4L22 41.6L30.6 30.6L25.8 30.6Z", 1, true]],
        "battery-level-90": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H39.5A3 3 0 0 0 42.5 36V28A3 3 0 0 0 39.5 25Z", 1, false]],
        "battery-level-90-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H39.5A3 3 0 0 0 42.5 36V28A3 3 0 0 0 39.5 25Z M29.35 22.4L21.15 33.4L25.95 33.4L23.75 41.6L32.35 30.6L27.55 30.6Z", 1, true]],
        "bluetooth-active": [["M17.73 22.77L37.96 43L33 47.96L33 16.04L37.96 21L17.73 41.23A2.5 2.5 0 0 0 21.27 44.77L45.04 21L28 3.96L28 60.04L45.04 43L21.27 19.23A2.5 2.5 0 0 0 17.73 22.77Z", 1, false]],
        "bluetooth-disabled": [["M17.73 22.77L37.96 43L33 47.96L33 16.04L37.96 21L17.73 41.23A2.5 2.5 0 0 0 21.27 44.77L45.04 21L28 3.96L28 60.04L45.04 43L21.27 19.23A2.5 2.5 0 0 0 17.73 22.77Z", 0.4, false], ["M7.73 12.77L49.73 54.77A2.5 2.5 0 0 0 53.27 51.23L11.27 9.23A2.5 2.5 0 0 0 7.73 12.77Z", 1, false]],
        "dialog-error": [["M6 32a26 26 0 1 0 52 0a26 26 0 1 0 -52 0ZM32 27.33L25.49 20.83L20.83 25.49L27.33 32L20.83 38.51L25.49 43.17L32 36.67L38.51 43.17L43.17 38.51L36.67 32L43.17 25.49L38.51 20.83Z", 1, true]],
        "dialog-warning": [["M32 6.5a5 5 0 0 1 4.4 2.6l22.3 40.6A5 5 0 0 1 54.3 57H9.7a5 5 0 0 1-4.4-7.3L27.6 9.1A5 5 0 0 1 32 6.5zM29 23L29 37.5A3 3 0 0 0 35 37.5L35 23A3 3 0 0 0 29 23ZM28.5 46.5a3.5 3.5 0 1 0 7 0a3.5 3.5 0 1 0 -7 0Z", 1, true]],
        "display-brightness": [["M20.5 32a11.5 11.5 0 1 0 23 0a11.5 11.5 0 1 0 -23 0ZM25.5 32a6.5 6.5 0 1 1 13 0a6.5 6.5 0 1 1 -13 0ZM32 23a9 9 0 0 0 0 18z M50.5 34.5L57.5 34.5A2.5 2.5 0 0 0 57.5 29.5L50.5 29.5A2.5 2.5 0 0 0 50.5 34.5ZM43.31 46.85L48.26 51.8A2.5 2.5 0 0 0 51.8 48.26L46.85 43.31A2.5 2.5 0 0 0 43.31 46.85ZM29.5 50.5L29.5 57.5A2.5 2.5 0 0 0 34.5 57.5L34.5 50.5A2.5 2.5 0 0 0 29.5 50.5ZM17.15 43.31L12.2 48.26A2.5 2.5 0 0 0 15.74 51.8L20.69 46.85A2.5 2.5 0 0 0 17.15 43.31ZM13.5 29.5L6.5 29.5A2.5 2.5 0 0 0 6.5 34.5L13.5 34.5A2.5 2.5 0 0 0 13.5 29.5ZM20.69 17.15L15.74 12.2A2.5 2.5 0 0 0 12.2 15.74L17.15 20.69A2.5 2.5 0 0 0 20.69 17.15ZM34.5 13.5L34.5 6.5A2.5 2.5 0 0 0 29.5 6.5L29.5 13.5A2.5 2.5 0 0 0 34.5 13.5ZM46.85 20.69L51.8 15.74A2.5 2.5 0 0 0 48.26 12.2L43.31 17.15A2.5 2.5 0 0 0 46.85 20.69Z", 1, false]],
        "document-save": [["M12 8h31l13 13v31a4 4 0 0 1-4 4H12a4 4 0 0 1-4-4V12a4 4 0 0 1 4-4zM20 14H38A2 2 0 0 1 40 16V23A2 2 0 0 1 38 25H20A2 2 0 0 1 18 23V16A2 2 0 0 1 20 14ZM19 35H45A2 2 0 0 1 47 37V48A2 2 0 0 1 45 50H19A2 2 0 0 1 17 48V37A2 2 0 0 1 19 35Z", 1, true]],
        "edit-copy": [["M22 16v-3a7 7 0 0 1 7-7h18a7 7 0 0 1 7 7v24a7 7 0 0 1-7 7h-2v-5h2a2 2 0 0 0 2-2V13a2 2 0 0 0-2-2H29a2 2 0 0 0-2 2v3z", 0.62, false], ["M15 19A7 7 0 0 0 8 26V51A7 7 0 0 0 15 58H35A7 7 0 0 0 42 51V26A7 7 0 0 0 35 19ZM15 24H35A2 2 0 0 1 37 26V51A2 2 0 0 1 35 53H15A2 2 0 0 1 13 51V26A2 2 0 0 1 15 24Z", 1, false]],
        "edit-delete": [["M11 19.75L53 19.75A2.75 2.75 0 0 0 53 14.25L11 14.25A2.75 2.75 0 0 0 11 19.75ZM27.3 16L27.3 12.3L36.7 12.3L36.7 16A2.3 2.3 0 0 0 41.3 16L41.3 7.7L22.7 7.7L22.7 16A2.3 2.3 0 0 0 27.3 16Z", 1, false], ["M16 23h32l-2.2 29.4a6 6 0 0 1-6 5.6H24.2a6 6 0 0 1-6-5.6zM26.8 30H26.8A2.4 2.4 0 0 1 29.2 32.4V46.6A2.4 2.4 0 0 1 26.8 49H26.8A2.4 2.4 0 0 1 24.4 46.6V32.4A2.4 2.4 0 0 1 26.8 30ZM37.2 30H37.2A2.4 2.4 0 0 1 39.6 32.4V46.6A2.4 2.4 0 0 1 37.2 49H37.2A2.4 2.4 0 0 1 34.8 46.6V32.4A2.4 2.4 0 0 1 37.2 30Z", 1, true]],
        "emblem-ok": [["M6 32a26 26 0 1 0 52 0a26 26 0 1 0 -52 0ZM18.2 34.8L28.57 45.17L46.37 26.23A3.25 3.25 0 0 0 41.63 21.77L28.43 35.83L22.8 30.2A3.25 3.25 0 0 0 18.2 34.8Z", 1, true]],
        "media-playback-pause": [["M17.5 10A4.5 4.5 0 0 0 13 14.5V49.5A4.5 4.5 0 0 0 17.5 54H22.5A4.5 4.5 0 0 0 27 49.5V14.5A4.5 4.5 0 0 0 22.5 10ZM41.5 10A4.5 4.5 0 0 0 37 14.5V49.5A4.5 4.5 0 0 0 41.5 54H46.5A4.5 4.5 0 0 0 51 49.5V14.5A4.5 4.5 0 0 0 46.5 10Z", 1, false]],
        "media-playback-start": [["M18 11.5v41a3.5 3.5 0 0 0 5.3 3l34-20.5a3.5 3.5 0 0 0 0-6L23.3 8.5a3.5 3.5 0 0 0-5.3 3z", 1, false]],
        "media-skip-backward": [["M12.2 12A3.2 3.2 0 0 0 9 15.2V48.8A3.2 3.2 0 0 0 12.2 52H12.3A3.2 3.2 0 0 0 15.5 48.8V15.2A3.2 3.2 0 0 0 12.3 12Z M55 14.5v35a3 3 0 0 1-4.6 2.5L23 34.5a3 3 0 0 1 0-5L50.4 12a3 3 0 0 1 4.6 2.5z", 1, false]],
        "media-skip-forward": [["M51.7 12A3.2 3.2 0 0 0 48.5 15.2V48.8A3.2 3.2 0 0 0 51.7 52H51.8A3.2 3.2 0 0 0 55 48.8V15.2A3.2 3.2 0 0 0 51.8 12Z M9 14.5v35a3 3 0 0 0 4.6 2.5L41 34.5a3 3 0 0 0 0-5L13.6 12A3 3 0 0 0 9 14.5z", 1, false]],
        "microphone-sensitivity-high": [["M32 5A8 8 0 0 0 24 13V27A8 8 0 0 0 32 35H32A8 8 0 0 0 40 27V13A8 8 0 0 0 32 5Z M14.5 27A17.5 17.5 0 0 0 49.5 27A2.5 2.5 0 0 0 44.5 27A12.5 12.5 0 0 1 19.5 27A2.5 2.5 0 0 0 14.5 27ZM29.5 42L29.5 54A2.5 2.5 0 0 0 34.5 54L34.5 42A2.5 2.5 0 0 0 29.5 42ZM23 58L41 58A2.5 2.5 0 0 0 41 53L23 53A2.5 2.5 0 0 0 23 58Z M55.22 36.35A26.3 26.3 0 0 0 55.22 11.65A2.3 2.3 0 0 0 51.16 13.81A21.7 21.7 0 0 1 51.16 34.19A2.3 2.3 0 0 0 55.22 36.35ZM8.78 11.65A26.3 26.3 0 0 0 8.78 36.35A2.3 2.3 0 0 0 12.84 34.19A21.7 21.7 0 0 1 12.84 13.81A2.3 2.3 0 0 0 8.78 11.65Z", 1, false]],
        "microphone-sensitivity-muted": [["M32 5A8 8 0 0 0 24 13V27A8 8 0 0 0 32 35H32A8 8 0 0 0 40 27V13A8 8 0 0 0 32 5Z M14.5 27A17.5 17.5 0 0 0 49.5 27A2.5 2.5 0 0 0 44.5 27A12.5 12.5 0 0 1 19.5 27A2.5 2.5 0 0 0 14.5 27ZM29.5 42L29.5 54A2.5 2.5 0 0 0 34.5 54L34.5 42A2.5 2.5 0 0 0 29.5 42ZM23 58L41 58A2.5 2.5 0 0 0 41 53L23 53A2.5 2.5 0 0 0 23 58Z", 0.42, false], ["M9.15 10.69L51.15 56.69A2.5 2.5 0 0 0 54.85 53.31L12.85 7.31A2.5 2.5 0 0 0 9.15 10.69Z", 1, false]],
        "network-wireless-disabled": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 0.4, false], ["M8.56 12.94L51.56 55.94A2.75 2.75 0 0 0 55.44 52.06L12.44 9.06A2.75 2.75 0 0 0 8.56 12.94Z", 1, false]],
        "network-wireless-offline": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 0.4, false], ["M49 41.76L42.99 35.75L38.75 39.99L44.76 46L38.75 52.01L42.99 56.25L49 50.24L55.01 56.25L59.25 52.01L53.24 46L59.25 39.99L55.01 35.75Z", 1, false]],
        "network-wireless-signal-excellent": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 1, false]],
        "network-wireless-signal-good": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 1, false], ["M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z", 0.4, false]],
        "network-wireless-signal-none": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 0.4, false]],
        "network-wireless-signal-ok": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 1, false], ["M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z", 0.4, false]],
        "network-wireless-signal-weak": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z", 0.4, false], ["M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 1, false]],
        "notifications": [["M32 7a4 4 0 0 1 4 4v1.2c7.6 1.8 13 8.6 13 16.8v9l4.4 6.6a2.6 2.6 0 0 1-2.2 4H12.8a2.6 2.6 0 0 1-2.2-4L15 38v-9c0-8.2 5.4-15 13-16.8V11a4 4 0 0 1 4-4z M25 51.5h14a7 7 0 0 1-14 0z", 1, false]],
        "notifications-disabled": [["M32 7a4 4 0 0 1 4 4v1.2c7.6 1.8 13 8.6 13 16.8v9l4.4 6.6a2.6 2.6 0 0 1-2.2 4H12.8a2.6 2.6 0 0 1-2.2-4L15 38v-9c0-8.2 5.4-15 13-16.8V11a4 4 0 0 1 4-4z M25 51.5h14a7 7 0 0 1-14 0z", 0.4, false], ["M7.23 10.77L53.23 56.77A2.5 2.5 0 0 0 56.77 53.23L10.77 7.23A2.5 2.5 0 0 0 7.23 10.77Z", 1, false]],
        "security-high": [["M32 5l22 8v17c0 14-9 24-22 29-13-5-22-15-22-29V13zM19.88 33.12L29.66 42.9L44.77 25.46A3 3 0 0 0 40.23 21.54L29.34 34.1L24.12 28.88A3 3 0 0 0 19.88 33.12Z", 1, true]],
        "security-low": [["M32 5l22 8v17c0 14-9 24-22 29-13-5-22-15-22-29V13zM32 10.6l16.8 6.1V30c0 11.2-6.9 19.4-16.8 23.6C22.1 49.4 15.2 41.2 15.2 30V16.7z", 1, true], ["M29 19.5L29 33A3 3 0 0 0 35 33L35 19.5A3 3 0 0 0 29 19.5ZM28.6 42a3.4 3.4 0 1 0 6.8 0a3.4 3.4 0 1 0 -6.8 0Z", 1, false]],
        "security-medium": [["M32 5l22 8v17c0 14-9 24-22 29-13-5-22-15-22-29V13zM32 10.6l16.8 6.1V30c0 11.2-6.9 19.4-16.8 23.6z", 1, true]],
        "system-lock-screen": [["M46 24A14 14 0 0 0 18 24A3 3 0 0 0 24 24A8 8 0 0 1 40 24A3 3 0 0 0 46 24ZM18 24L18 31A3 3 0 0 0 24 31L24 24A3 3 0 0 0 18 24ZM40 24L40 31A3 3 0 0 0 46 31L46 24A3 3 0 0 0 40 24Z", 1, false], ["M19 28A8 8 0 0 0 11 36V49A8 8 0 0 0 19 57H45A8 8 0 0 0 53 49V36A8 8 0 0 0 45 28ZM32 36a4.5 4.5 0 0 1 2.2 8.4V49a2.2 2.2 0 0 1-4.4 0v-4.6A4.5 4.5 0 0 1 32 36z", 1, true]],
        "system-log-out": [["M27 7L10 7L10 57L27 57A3 3 0 0 0 27 51L16 51L16 13L27 13A3 3 0 0 0 27 7Z M25 35L53 35A3 3 0 0 0 53 29L25 29A3 3 0 0 0 25 35ZM41.88 23.62L50.26 32L41.88 40.38A3 3 0 0 0 46.12 44.62L58.74 32L46.12 19.38A3 3 0 0 0 41.88 23.62Z", 1, false]],
        "system-reboot": [["M28.87 10.72A22.5 22.5 0 1 0 52.86 24.57A3 3 0 0 0 47.3 26.82A16.5 16.5 0 1 1 29.7 16.66A3 3 0 0 0 28.87 10.72ZM37.92 14.42L28.23 6.16L30.34 21.22Z M26.5 33a5.5 5.5 0 1 0 11 0a5.5 5.5 0 1 0 -11 0Z", 1, false]],
        "system-search": [["M8 27a19 19 0 1 0 38 0a19 19 0 1 0 -38 0ZM14 27a13 13 0 1 1 26 0a13 13 0 1 1 -26 0Z M38.03 42.97L51.53 56.47A3.5 3.5 0 0 0 56.47 51.53L42.97 38.03A3.5 3.5 0 0 0 38.03 42.97Z", 1, false]],
        "system-shutdown": [["M18.81 15.16A23 23 0 1 0 45.19 15.16A3 3 0 0 0 41.75 20.07A17 17 0 1 1 22.25 20.07A3 3 0 0 0 18.81 15.16Z M29 8L29 31A3 3 0 0 0 35 31L35 8A3 3 0 0 0 29 8Z", 1, false]],
        "system-suspend": [["M50.56 41.84A22 22 0 1 1 28.87 12.03A18.5 18.5 0 0 0 50.56 41.84Z M50 10l1.8 4.2 4.2 1.8-4.2 1.8-1.8 4.2-1.8-4.2-4.2-1.8 4.2-1.8z", 1, false]],
        "view-refresh": [["M51.08 20.08A22.5 22.5 0 0 0 11.61 22.49A3 3 0 0 0 17.05 25.03A16.5 16.5 0 0 1 45.99 23.26A3 3 0 0 0 51.08 20.08ZM51.38 29.85L54.98 17.64L42.09 25.69Z M12.92 43.92A22.5 22.5 0 0 0 52.39 41.51A3 3 0 0 0 46.95 38.97A16.5 16.5 0 0 1 18.01 40.74A3 3 0 0 0 12.92 43.92ZM12.62 34.15L9.02 46.36L21.91 38.31Z", 1, false]],
        "weather-clear": [["M20.5 32a11.5 11.5 0 1 0 23 0a11.5 11.5 0 1 0 -23 0Z M50.5 34.5L57.5 34.5A2.5 2.5 0 0 0 57.5 29.5L50.5 29.5A2.5 2.5 0 0 0 50.5 34.5ZM43.31 46.85L48.26 51.8A2.5 2.5 0 0 0 51.8 48.26L46.85 43.31A2.5 2.5 0 0 0 43.31 46.85ZM29.5 50.5L29.5 57.5A2.5 2.5 0 0 0 34.5 57.5L34.5 50.5A2.5 2.5 0 0 0 29.5 50.5ZM17.15 43.31L12.2 48.26A2.5 2.5 0 0 0 15.74 51.8L20.69 46.85A2.5 2.5 0 0 0 17.15 43.31ZM13.5 29.5L6.5 29.5A2.5 2.5 0 0 0 6.5 34.5L13.5 34.5A2.5 2.5 0 0 0 13.5 29.5ZM20.69 17.15L15.74 12.2A2.5 2.5 0 0 0 12.2 15.74L17.15 20.69A2.5 2.5 0 0 0 20.69 17.15ZM34.5 13.5L34.5 6.5A2.5 2.5 0 0 0 29.5 6.5L29.5 13.5A2.5 2.5 0 0 0 34.5 13.5ZM46.85 20.69L51.8 15.74A2.5 2.5 0 0 0 48.26 12.2L43.31 17.15A2.5 2.5 0 0 0 46.85 20.69Z", 1, false]],
        "weather-clear-night": [["M47.43 42.76A20 20 0 1 1 28.02 15.02A17 17 0 0 0 47.43 42.76Z M48 8l1.8 4.2 4.2 1.8-4.2 1.8-1.8 4.2-1.8-4.2-4.2-1.8 4.2-1.8zM56 25l1.8 4.2 4.2 1.8-4.2 1.8-1.8 4.2-1.8-4.2-4.2-1.8 4.2-1.8z", 1, false]],
        "weather-few-clouds": [["M34.5 21a8.5 8.5 0 1 0 17 0a8.5 8.5 0 1 0 -17 0Z M56.5 23.1L61.5 23.1A2.1 2.1 0 0 0 61.5 18.9L56.5 18.9A2.1 2.1 0 0 0 56.5 23.1ZM51.06 32.03L54.6 35.57A2.1 2.1 0 0 0 57.57 32.6L54.03 29.06A2.1 2.1 0 0 0 51.06 32.03ZM34.94 9.97L31.4 6.43A2.1 2.1 0 0 0 28.43 9.4L31.97 12.94A2.1 2.1 0 0 0 34.94 9.97ZM45.1 7.5L45.1 2.5A2.1 2.1 0 0 0 40.9 2.5L40.9 7.5A2.1 2.1 0 0 0 45.1 7.5ZM54.03 12.94L57.57 9.4A2.1 2.1 0 0 0 54.6 6.43L51.06 9.97A2.1 2.1 0 0 0 54.03 12.94Z M12.48 56a8.6 8.6 0 0 1 -1.03 -17.11a12.04 12.04 0 0 1 22.88 -2.24A9.89 9.89 0 0 1 33.98 56Z", 1, false]],
        "weather-few-clouds-night": [["M55.46 22.66A12 12 0 1 1 43.81 6.01A10.2 10.2 0 0 0 55.46 22.66Z M12.48 56a8.6 8.6 0 0 1 -1.03 -17.11a12.04 12.04 0 0 1 22.88 -2.24A9.89 9.89 0 0 1 33.98 56Z M56.5 4.4l1.4 3.2 3.2 1.4 -3.2 1.4 -1.4 3.2 -1.4 -3.2 -3.2 -1.4 3.2 -1.4z", 1, false]],
        "weather-fog": [["M19.8 31.85a8.5 8.5 0 0 1 -1.02 -16.91a11.9 11.9 0 0 1 22.61 -2.21A9.78 9.78 0 0 1 41.05 31.85Z M10 36.5L54 36.5A2.5 2.5 0 0 1 54 41.5L10 41.5A2.5 2.5 0 0 1 10 36.5Z M7 45L43 45A2.5 2.5 0 0 1 43 50L7 50A2.5 2.5 0 0 1 7 45Z M21 53.5L57 53.5A2.5 2.5 0 0 1 57 58.5L21 58.5A2.5 2.5 0 0 1 21 53.5Z", 1, false]],
        "weather-overcast": [["M32.96 32.52a7.2 7.2 0 0 1 -0.86 -14.33a10.08 10.08 0 0 1 19.15 -1.87A8.28 8.28 0 0 1 50.96 32.52Z", 0.45, false], ["M16 54a10 10 0 0 1 -1.2 -19.9a14 14 0 0 1 26.6 -2.6A11.5 11.5 0 0 1 41 54Z", 1, false]],
        "weather-severe-alert": [["M29.4 10.5Q32 6 34.6 10.5L58.3 51.5Q60.9 56 55.7 56H8.3Q3.1 56 5.7 51.5Z M29.5 24L29.5 38A2.5 2.5 0 0 0 34.5 38L34.5 24A2.5 2.5 0 0 0 29.5 24Z M29.2 46a2.8 2.8 0 1 0 5.6 0a2.8 2.8 0 1 0 -5.6 0Z", 1, true]],
        "weather-showers": [["M18 41a10 10 0 0 1 -1.2 -19.9a14 14 0 0 1 26.6 -2.6A11.5 11.5 0 0 1 43 41Z M18.63 46.21L15.63 55.21A2.5 2.5 0 0 0 20.37 56.79L23.37 47.79A2.5 2.5 0 0 0 18.63 46.21ZM30.63 46.21L27.63 55.21A2.5 2.5 0 0 0 32.37 56.79L35.37 47.79A2.5 2.5 0 0 0 30.63 46.21ZM42.63 46.21L39.63 55.21A2.5 2.5 0 0 0 44.37 56.79L47.37 47.79A2.5 2.5 0 0 0 42.63 46.21Z", 1, false]],
        "weather-snow": [["M18 41a10 10 0 0 1 -1.2 -19.9a14 14 0 0 1 26.6 -2.6A11.5 11.5 0 0 1 43 41Z M19 44.8l1.8 4.4 4.4 1.8 -4.4 1.8 -1.8 4.4 -1.8 -4.4 -4.4 -1.8 4.4 -1.8zM32 46.3l1.8 4.4 4.4 1.8 -4.4 1.8 -1.8 4.4 -1.8 -4.4 -4.4 -1.8 4.4 -1.8zM45 44.8l1.8 4.4 4.4 1.8 -4.4 1.8 -1.8 4.4 -1.8 -4.4 -4.4 -1.8 4.4 -1.8z", 1, false]],
        "weather-storm": [["M18 40a10 10 0 0 1 -1.2 -19.9a14 14 0 0 1 26.6 -2.6A11.5 11.5 0 0 1 43 40Z M34 42L25.5 51.5L31.5 51.5L28.5 60.5L39 48.5L33 48.5Z", 1, false]],
        "weather-windy": [["M8 18.3L40 18.3A2.7 2.7 0 0 1 40 23.7L8 23.7A2.7 2.7 0 0 1 8 18.3Z M16 29.3L56 29.3A2.7 2.7 0 0 1 56 34.7L16 34.7A2.7 2.7 0 0 1 16 29.3Z M8 40.3L32 40.3A2.7 2.7 0 0 1 32 45.7L8 45.7A2.7 2.7 0 0 1 8 40.3Z", 1, false]]
    })
    // T0133:TABLES:END
    Process {
        running: true
        command: ["sh", "-c", 'for d in "$@"; do if [ -d "$d" ]; then for f in "$d"/*.svg; do [ -e "$f" ] && echo "$f"; done; fi; done; '
                  + 'for n in ' + li.brandNames.join(" ") + '; do for s in scalable 512x512 256x256 192x192 128x128 96x96 64x64 48x48; do for e in svg png; do '
                  + 'f=/usr/share/icons/hicolor/$s/apps/$n.$e; if [ -e "$f" ]; then echo "brand:$f"; break 2; fi; done; done; done; exit 0',
                  "sh"].concat(li.dirs, li.dirs4k)
        stdout: StdioCollector {
            onStreamFinished: {
                var m = {}, k = {}, b = {}, L = String(this.text).split("\n");
                for (var i = 0; i < L.length; i++) {
                    var p = L[i];
                    if (!p || p.length < 5) continue;
                    var n = p.substring(p.lastIndexOf("/") + 1, p.length - 4);
                    if (p.indexOf("brand:") === 0) { b[n] = "file://" + p.substring(6); continue; }
                    var t = p.indexOf("/icons/NYXUS-Magma/") >= 0 ? m : k;
                    if (t[n] === undefined) t[n] = "file://" + p;
                }
                li.magma = m;
                li.nyxus4k = k;
                li.brand = b;
                li.listed = true;
            }
        }
    }
    function path(name) {
        var s = String(name || "");
        if (s === "") return "";
        if (s.charAt(0) === "/") return "file://" + s;
        if (s.indexOf("file://") === 0) return s;
        if (Theme.lookMagma && li.magma[s] !== undefined) return li.magma[s];
        if (li.nyxus4k[s] !== undefined) return li.nyxus4k[s];
        if (!Theme.lookMagma && li.brand[s] !== undefined) return li.brand[s];
        // before the listing has arrived: the same file the listing will name (T-0133). Not on Magma: there the answer
        // comes when it did before T-0133, with the listing, because the bar's mirror shows an art only if it was there
        // from the start (TileFall, `asWas`), and Magma's mirrors are to stay what they were
        if (!Theme.lookMagma && !li.listed && li.root4k !== "" && li.where[s] !== undefined)
            return "file://" + li.root4k + "/" + li.where[s] + "/" + s + ".svg";
        // A name no icon theme draws is "no icon" (""), so the caller falls back to the app's letter
        // plate. Quickshell 0.3.2 ignores iconPath's `check` argument and answers image://icon/<name>
        // for anything, which the icon provider paints as its "missing" picture: the Start showed an
        // app with no icon as a crossed disc on a plate (measured in the lane 1 harness, IconTiers).
        return Quickshell.hasThemeIcon(s) ? Quickshell.iconPath(s) : "";
    }

    // ---- T-0133: art that carries its own body ---------------------------------------------------------------------
    // The file of a name nyxus-4k draws as a whole object: an app or device on its plate, a folder, a sheet. "" for a
    // glyph-only sign (status, actions), for a name the theme does not draw (the caller keeps today's drawing), and on
    // Magma for a name the Magma overlay draws (path() answers with the overlay there, as before).
    // On Magma always "": that look keeps its overlay and the house drawings, as before T-0133.
    function own(name) {
        if (Theme.lookMagma) return "";
        var u = li.path(name);
        return /\/nyxus-4k\/scalable\/(apps|places|devices|mimetypes)\/[^\/]+$/.test(u) ? u : "";
    }
    // The same for a tile on the bar or in Start: an app or a device only. A folder or a sheet as an app's icon (the
    // shell's default, "application-x-executable", for a pin or a window with none of its own) is a bare picture, not a
    // plate, so it stays on the house plate as before. Files asks own(): it shows all four kinds.
    function ownTile(name) {
        var u = li.own(name);
        return /\/scalable\/(apps|devices)\/[^\/]+$/.test(u) ? u : "";
    }
    // ---- the house tile's own drawing (MatteTile's template plate), here so the tile and the bar's mirror build the
    // same picture from one rule. A house app is a nyxus-* name whose glyph MatteGlyphs.js carries (the callers look
    // it up there); "nyxus-cards" is a bare logo and gets the plate of an outside app.
    function houseApp(icon) {
        var s = String(icon || "");
        return s.indexOf("nyxus-") === 0 && s !== "nyxus-cards";
    }
    function inked(svg, bleed) {
        var r = String(svg);
        for (var i = 0; i < Theme.matteInks.length; i++) r = r.split("{c" + i + "}").join(bleed ? (i === 4 ? "#050407" : "#F3EEF2") : Theme.matteInks[i]);
        return r;
    }
    function plateSvg(hue, deep, glyph, bleed) {
        var h = String(hue), d = String(deep);
        return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">'
             + '<defs><linearGradient id="ground" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="' + Theme.matteGroundA + '"/><stop offset="1" stop-color="' + Theme.matteGroundB + '"/></linearGradient>'
             + '<radialGradient id="bloom" cx="0.5" cy="0.16" r="0.7"><stop offset="0" stop-color="' + h + '" stop-opacity="' + Theme.matteBloomA + '"/><stop offset="1" stop-color="' + h + '" stop-opacity="0"/></radialGradient>'
             + '<linearGradient id="arc" gradientUnits="userSpaceOnUse" x1="80" y1="0" x2="432" y2="0"><stop offset="0" stop-color="' + h + '"/><stop offset="1" stop-color="' + d + '"/></linearGradient></defs>'
             + (bleed ? '' : '<rect x="26" y="26" width="460" height="460" rx="116" fill="url(#ground)"/>'
             + '<rect x="26" y="26" width="460" height="460" rx="116" fill="url(#bloom)"/>'
             + '<path d="M80 60 H432" stroke="url(#arc)" stroke-width="14" stroke-linecap="round" fill="none"/>'
             + '<rect x="27" y="27" width="458" height="458" rx="115" fill="none" stroke="' + h + '" stroke-opacity="' + Theme.matteEdgeA + '" stroke-width="2"/>')
             + glyph + '</svg>';
    }
    // T-0133, Files: the theme's picture for one entry of a folder listing ({ dir, path, kind, type } as files-io.py
    // gives them). entryName is the theme's name for it ("" where the theme draws none: the view keeps its house glyph);
    // entryArt is the file, by own(), so it is "" too when another theme is the look's. The standard folders of the
    // home folder wear their own picture, every other folder the plain one.
    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property var homeArt: ({ "Desktop": "user-desktop", "Documents": "folder-documents", "Downloads": "folder-downloads",
                                      "Music": "folder-music", "Pictures": "folder-pictures", "Videos": "folder-videos",
                                      "Projects": "folder-projects" })
    // T-0171: the kinds the theme draws by the file's ending, whatever the lister called the file (a sheet of sums is a
    // "doc" to it, a disc image an "archive"): the ending says more than the kind does.
    readonly property var endArt: ({ "xls": "x-office-spreadsheet", "xlsx": "x-office-spreadsheet", "ods": "x-office-spreadsheet", "csv": "x-office-spreadsheet",
        "ppt": "x-office-presentation", "pptx": "x-office-presentation", "odp": "x-office-presentation",
        "epub": "application-epub+zip", "mobi": "application-epub+zip", "iso": "application-x-cd-image", "img": "application-x-cd-image" })
    function entryName(ent) {
        if (!ent) return "";
        var x = String(ent.type || "").toLowerCase();
        if (ent.dir) {
            var p = String(ent.path || ""), i = p.lastIndexOf("/");
            var mine = li.homeDir !== "" && i > 0 && p.substring(0, i) === li.homeDir ? li.homeArt[p.substring(i + 1)] : undefined;
            return mine !== undefined ? mine : "folder";
        }
        var byEnd = li._own(li.endArt, x);
        if (byEnd !== undefined) return byEnd;
        switch (ent.kind) {
        case "image": return x === "png" ? "image-png" : (x === "jpg" || x === "jpeg") ? "image-jpeg" : "image-x-generic";
        case "video": return x === "mp4" ? "video-mp4" : "video-x-generic";
        case "audio": return x === "mp3" ? "audio-mpeg" : "audio-x-generic";
        case "archive": return x === "zip" ? "application-zip" : "application-x-archive";
        case "pdf": return "application-pdf";
        case "code": return x === "py" ? "text-x-python" : (x === "sh" || x === "bash" || x === "zsh" || x === "fish") ? "application-x-shellscript"
                          : x === "json" ? "application-json" : (x === "js" || x === "lua" || x === "pl" || x === "rb") ? "text-x-script" : "text-x-generic";
        case "text": return "text-plain";
        case "doc": return "x-office-document";
        }
        // T-0171: a file of no kind the theme knows is still a file, and wears the plain sheet
        return x === "ttf" ? "font-ttf" : (x === "otf" || x === "woff" || x === "woff2") ? "font-x-generic" : "application-octet-stream";
    }
    function entryArt(ent) {
        var n = li.entryName(ent);
        return n === "" ? "" : li.own(n);
    }
    // Where that art goes in a square of `size`. An app or device plate is 212 of the file's 256 units wide and sits 4
    // units above the middle (its contact shadow is under it); the house plate it stands beside is 460 of 512. So the
    // file is drawn a little larger than the square, on whole pixels, and the two plates come out the same size on the
    // same centre. A folder or a sheet fills its square as it is.
    function fit(url, size) {
        if (/\/scalable\/(apps|devices)\//.test(String(url))) {
            var px = Math.round(size * (460 / 512) / (212 / 256) / 2) * 2 + (size % 2);
            return Qt.rect((size - px) / 2, Math.round((size - px) / 2 + px * 4 / 256), px, px);
        }
        return Qt.rect(0, 0, size, size);
    }

    // ---- T-0133: the one-colour twins ------------------------------------------------------------------------------
    // The outline of a twin by its theme name (no "-symbolic"): up to four groups [path data, opacity, even-odd] on the
    // 64 grid, or null for a name the theme has no twin of. The caller fills them in its own ink (see Vitals, FlyCard).
    // On Magma always null: the bar and the Control Center draw their house signs there, as before T-0133.
    function sign(name) {
        if (Theme.lookMagma) return null;
        var s = String(name || "");
        var t = li._own(li.signs, s);
        if (t === undefined && li._own(li.signAlias, s) !== undefined) t = li._own(li.signs, li.signAlias[s]);
        return t === undefined ? null : t;
    }
    // The shell's own names for a sign (SetIcons.js) -> the theme's. A name that is not here keeps its house drawing:
    // nyxus-4k does not draw it, or the function already has a known sign that the theme's picture would change.
    readonly property var houseSign: ({
        "wifi-0": "network-wireless-signal-none", "wifi-1": "network-wireless-signal-weak",
        "wifi-2": "network-wireless-signal-ok", "wifi-3": "network-wireless-signal-good",
        "wifi-4": "network-wireless-signal-excellent", "wifi-off": "network-wireless-disabled",
        "wifi-none": "network-wireless-offline",      // on, nothing joined (the Control Center's name for it; the house set has none)
        "bt": "bluetooth-active", "bt-off": "bluetooth-disabled",
        "vol-muted": "audio-volume-muted", "vol-low": "audio-volume-low", "vol-mid": "audio-volume-medium",
        "vol-high": "audio-volume-high",
        "mic": "microphone-sensitivity-high", "mic-off": "microphone-sensitivity-muted",
        "bright": "display-brightness", "bell": "notifications", "dnd": "notifications-disabled",
        "power": "system-shutdown", "shutdown": "system-shutdown", "lock": "system-lock-screen", "restart": "system-reboot", "sleep": "system-suspend",
        "logout": "system-log-out", "search": "system-search",
        "play": "media-playback-start", "pause": "media-playback-pause", "prev": "media-skip-backward",
        "next": "media-skip-forward"
    })
    function signFor(house) {
        var n = li.houseSign[String(house || "")];
        return n === undefined ? null : li.sign(n);
    }
    // The battery's twin for a charge: the theme's step at or under it (ten steps of 10 %), so the bar never shows more
    // than there is: 99 % is the 90 step, 39 % the 30 step, under 10 % the empty body with its mark. With the bolt while
    // it charges: the bar stays at full strength; the bolt is cut out of its middle from 50 %, and stands beside it under that.
    function batteryStep(percent) {
        var p = Math.max(0, Math.min(100, Number(percent) || 0));
        return Math.floor(p / 10) * 10;
    }
    function batterySign(percent, charging) { return li.sign(li.batteryName(percent, charging)); }
    // Wi-Fi's twin: switched off (the fan dimmed under a slash), on with nothing joined (the fan dimmed and a cross: so
    // also a computer on a cable, or one without an adapter), or the strength of the network it is on (0..100).
    function wifiSign(on, joined, percent) { return li.sign(li.wifiName(on, joined, percent)); }
    function volumeSign(level, muted) { return li.sign(li.volumeName(level, muted)); }

    // ---- T-0165: the small signs in their own strong colours ----------------------------------------------------------
    // Owner, 2026-12-23, shown the bar's small signs in white and in strong colour: "yes thats better perfct", and
    // "anywhere those little icons are they will be the same throughout my system". So a sign that stands for a thing or
    // a state (Wi-Fi, Bluetooth, sound, brightness, the battery, a drive, a keyboard, a phone) is the theme's COLOUR icon,
    // and its colours come from this one place:
    //   strong            the theme's six tones (docs/ICONS-4K.md), each made stronger by one rule: the colour 1.45 times
    //                     as far from its own grey, the contrast 1.06 (what the approved picture did to the theme's
    //                     files). tests/test_t0165_icon_tables.py holds it to the theme and to the rule. No other file
    //                     of the shell names a colour for a sign.
    //   tint(name)        a colour status icon as up to three groups [path, opacity, even-odd, tone], or null where the
    //                     sign is one ink: a name the theme has no status icon of (the action glyphs are controls and
    //                     stay ink), "White app icons" on, and Magma. The painter below (LookIcons.Sign) fills
    //                     it, and asks sign() for the one-ink twin when this answers null: so every surface that shows
    //                     a sign through that painter shows the same one.
    //   thing(name, lit)  a device of the theme without its dark plate, as a picture source: the drawing's own elements
    //                     with the strong tones where the file had its soft ones.
    //   wifiName / volumeName / batteryName   which sign a state is, by name, for both of the above.
    // T0165:TABLES:BEGIN
    // Made from icons/nyxus-4k by tests/test_t0165_icon_tables.py --write; that test holds it to the files.
    readonly property var tints: ({
        "audio-volume-high": [["M8 24h8l10.5-9.6A1.5 1.5 0 0 1 29 15.5v33a1.5 1.5 0 0 1-2.5 1.1L16 40H8a2 2 0 0 1-2-2V26a2 2 0 0 1 2-2z M36.22 41.2A13.75 13.75 0 0 0 36.22 22.8A2.75 2.75 0 0 0 32.13 26.48A8.25 8.25 0 0 1 32.13 37.52A2.75 2.75 0 0 0 36.22 41.2Z M43.28 47.56A23.25 23.25 0 0 0 43.28 16.44A2.75 2.75 0 0 0 39.19 20.12A17.75 17.75 0 0 1 39.19 43.88A2.75 2.75 0 0 0 43.28 47.56Z M50.34 53.91A32.75 32.75 0 0 0 50.34 10.09A2.75 2.75 0 0 0 46.25 13.77A27.25 27.25 0 0 1 46.25 50.23A2.75 2.75 0 0 0 50.34 53.91Z", 1, false, "P"]],
        "audio-volume-low": [["M8 24h8l10.5-9.6A1.5 1.5 0 0 1 29 15.5v33a1.5 1.5 0 0 1-2.5 1.1L16 40H8a2 2 0 0 1-2-2V26a2 2 0 0 1 2-2z M36.22 41.2A13.75 13.75 0 0 0 36.22 22.8A2.75 2.75 0 0 0 32.13 26.48A8.25 8.25 0 0 1 32.13 37.52A2.75 2.75 0 0 0 36.22 41.2Z", 1, false, "P"], ["M43.28 47.56A23.25 23.25 0 0 0 43.28 16.44A2.75 2.75 0 0 0 39.19 20.12A17.75 17.75 0 0 1 39.19 43.88A2.75 2.75 0 0 0 43.28 47.56Z M50.34 53.91A32.75 32.75 0 0 0 50.34 10.09A2.75 2.75 0 0 0 46.25 13.77A27.25 27.25 0 0 1 46.25 50.23A2.75 2.75 0 0 0 50.34 53.91Z", 0.24, false, "P"]],
        "audio-volume-medium": [["M8 24h8l10.5-9.6A1.5 1.5 0 0 1 29 15.5v33a1.5 1.5 0 0 1-2.5 1.1L16 40H8a2 2 0 0 1-2-2V26a2 2 0 0 1 2-2z M36.22 41.2A13.75 13.75 0 0 0 36.22 22.8A2.75 2.75 0 0 0 32.13 26.48A8.25 8.25 0 0 1 32.13 37.52A2.75 2.75 0 0 0 36.22 41.2Z M43.28 47.56A23.25 23.25 0 0 0 43.28 16.44A2.75 2.75 0 0 0 39.19 20.12A17.75 17.75 0 0 1 39.19 43.88A2.75 2.75 0 0 0 43.28 47.56Z", 1, false, "P"], ["M50.34 53.91A32.75 32.75 0 0 0 50.34 10.09A2.75 2.75 0 0 0 46.25 13.77A27.25 27.25 0 0 1 46.25 50.23A2.75 2.75 0 0 0 50.34 53.91Z", 0.24, false, "P"]],
        "audio-volume-muted": [["M8 24h8l10.5-9.6A1.5 1.5 0 0 1 29 15.5v33a1.5 1.5 0 0 1-2.5 1.1L16 40H8a2 2 0 0 1-2-2V26a2 2 0 0 1 2-2z M36.22 41.2A13.75 13.75 0 0 0 36.22 22.8A2.75 2.75 0 0 0 32.13 26.48A8.25 8.25 0 0 1 32.13 37.52A2.75 2.75 0 0 0 36.22 41.2Z", 0.42, false, "P"], ["M7.56 12.44L50.56 55.44A2.75 2.75 0 0 0 54.44 51.56L11.44 8.56A2.75 2.75 0 0 0 7.56 12.44Z", 1, false, "R"]],
        "battery-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M32 23.5L22.5 33.2L28 33.2L25.5 40.5L35.5 30.8L30 30.8Z", 1, false, "E"]],
        "battery-level-0": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M26.5 26.5L26.5 33A2 2 0 0 0 30.5 33L30.5 26.5A2 2 0 0 0 26.5 26.5ZM26.3 38.2a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0 -4.4 0Z", 1, false, "R"]],
        "battery-level-0-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M31.1 22.4L22.9 33.4L27.7 33.4L25.5 41.6L34.1 30.6L29.3 30.6Z", 1, true, "A"]],
        "battery-level-10": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M12.75 25A1.75 1.75 0 0 0 11 26.75V37.25A1.75 1.75 0 0 0 12.75 39H12.75A1.75 1.75 0 0 0 14.5 37.25V26.75A1.75 1.75 0 0 0 12.75 25Z", 1, false, "A"]],
        "battery-level-10-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M12.75 25A1.75 1.75 0 0 0 11 26.75V37.25A1.75 1.75 0 0 0 12.75 39H12.75A1.75 1.75 0 0 0 14.5 37.25V26.75A1.75 1.75 0 0 0 12.75 25Z M32.85 22.4L24.65 33.4L29.45 33.4L27.25 41.6L35.85 30.6L31.05 30.6Z", 1, true, "A"]],
        "battery-level-100": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H43A3 3 0 0 0 46 36V28A3 3 0 0 0 43 25Z", 1, false, "P"]],
        "battery-level-100-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H43A3 3 0 0 0 46 36V28A3 3 0 0 0 43 25Z M31.1 22.4L22.9 33.4L27.7 33.4L25.5 41.6L34.1 30.6L29.3 30.6Z", 1, true, "E"]],
        "battery-level-20": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H15A3 3 0 0 0 18 36V28A3 3 0 0 0 15 25Z", 1, false, "A"]],
        "battery-level-20-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H15A3 3 0 0 0 18 36V28A3 3 0 0 0 15 25Z M34.6 22.4L26.4 33.4L31.2 33.4L29 41.6L37.6 30.6L32.8 30.6Z", 1, true, "A"]],
        "battery-level-30": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H18.5A3 3 0 0 0 21.5 36V28A3 3 0 0 0 18.5 25Z", 1, false, "P"]],
        "battery-level-30-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H18.5A3 3 0 0 0 21.5 36V28A3 3 0 0 0 18.5 25Z M36.35 22.4L28.15 33.4L32.95 33.4L30.75 41.6L39.35 30.6L34.55 30.6Z", 1, true, "E"]],
        "battery-level-40": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H22A3 3 0 0 0 25 36V28A3 3 0 0 0 22 25Z", 1, false, "P"]],
        "battery-level-40-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H22A3 3 0 0 0 25 36V28A3 3 0 0 0 22 25Z M38.1 22.4L29.9 33.4L34.7 33.4L32.5 41.6L41.1 30.6L36.3 30.6Z", 1, true, "E"]],
        "battery-level-50": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H25.5A3 3 0 0 0 28.5 36V28A3 3 0 0 0 25.5 25Z", 1, false, "P"]],
        "battery-level-50-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H25.5A3 3 0 0 0 28.5 36V28A3 3 0 0 0 25.5 25Z M22.35 22.4L14.15 33.4L18.95 33.4L16.75 41.6L25.35 30.6L20.55 30.6Z", 1, true, "E"]],
        "battery-level-60": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H29A3 3 0 0 0 32 36V28A3 3 0 0 0 29 25Z", 1, false, "P"]],
        "battery-level-60-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H29A3 3 0 0 0 32 36V28A3 3 0 0 0 29 25Z M24.1 22.4L15.9 33.4L20.7 33.4L18.5 41.6L27.1 30.6L22.3 30.6Z", 1, true, "E"]],
        "battery-level-70": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H32.5A3 3 0 0 0 35.5 36V28A3 3 0 0 0 32.5 25Z", 1, false, "P"]],
        "battery-level-70-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H32.5A3 3 0 0 0 35.5 36V28A3 3 0 0 0 32.5 25Z M25.85 22.4L17.65 33.4L22.45 33.4L20.25 41.6L28.85 30.6L24.05 30.6Z", 1, true, "E"]],
        "battery-level-80": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H36A3 3 0 0 0 39 36V28A3 3 0 0 0 36 25Z", 1, false, "P"]],
        "battery-level-80-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H36A3 3 0 0 0 39 36V28A3 3 0 0 0 36 25Z M27.6 22.4L19.4 33.4L24.2 33.4L22 41.6L30.6 30.6L25.8 30.6Z", 1, true, "E"]],
        "battery-level-90": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H39.5A3 3 0 0 0 42.5 36V28A3 3 0 0 0 39.5 25Z", 1, false, "P"]],
        "battery-level-90-charging": [["M11 17A8 8 0 0 0 3 25V39A8 8 0 0 0 11 47H46A8 8 0 0 0 54 39V25A8 8 0 0 0 46 17ZM11 22H46A3 3 0 0 1 49 25V39A3 3 0 0 1 46 42H11A3 3 0 0 1 8 39V25A3 3 0 0 1 11 22ZM58.5 26A2.5 2.5 0 0 0 56 28.5V35.5A2.5 2.5 0 0 0 58.5 38H58.5A2.5 2.5 0 0 0 61 35.5V28.5A2.5 2.5 0 0 0 58.5 26Z", 1, false, "P"], ["M14 25A3 3 0 0 0 11 28V36A3 3 0 0 0 14 39H39.5A3 3 0 0 0 42.5 36V28A3 3 0 0 0 39.5 25Z M29.35 22.4L21.15 33.4L25.95 33.4L23.75 41.6L32.35 30.6L27.55 30.6Z", 1, true, "E"]],
        "bluetooth-active": [["M17.73 22.77L37.96 43L33 47.96L33 16.04L37.96 21L17.73 41.23A2.5 2.5 0 0 0 21.27 44.77L45.04 21L28 3.96L28 60.04L45.04 43L21.27 19.23A2.5 2.5 0 0 0 17.73 22.77Z", 1, false, "P"]],
        "bluetooth-disabled": [["M17.73 22.77L37.96 43L33 47.96L33 16.04L37.96 21L17.73 41.23A2.5 2.5 0 0 0 21.27 44.77L45.04 21L28 3.96L28 60.04L45.04 43L21.27 19.23A2.5 2.5 0 0 0 17.73 22.77Z", 0.4, false, "P"], ["M7.73 12.77L49.73 54.77A2.5 2.5 0 0 0 53.27 51.23L11.27 9.23A2.5 2.5 0 0 0 7.73 12.77Z", 1, false, "R"]],
        "display-brightness": [["M20.5 32a11.5 11.5 0 1 0 23 0a11.5 11.5 0 1 0 -23 0ZM25.5 32a6.5 6.5 0 1 1 13 0a6.5 6.5 0 1 1 -13 0ZM32 23a9 9 0 0 0 0 18z M50.5 34.5L57.5 34.5A2.5 2.5 0 0 0 57.5 29.5L50.5 29.5A2.5 2.5 0 0 0 50.5 34.5ZM43.31 46.85L48.26 51.8A2.5 2.5 0 0 0 51.8 48.26L46.85 43.31A2.5 2.5 0 0 0 43.31 46.85ZM29.5 50.5L29.5 57.5A2.5 2.5 0 0 0 34.5 57.5L34.5 50.5A2.5 2.5 0 0 0 29.5 50.5ZM17.15 43.31L12.2 48.26A2.5 2.5 0 0 0 15.74 51.8L20.69 46.85A2.5 2.5 0 0 0 17.15 43.31ZM13.5 29.5L6.5 29.5A2.5 2.5 0 0 0 6.5 34.5L13.5 34.5A2.5 2.5 0 0 0 13.5 29.5ZM20.69 17.15L15.74 12.2A2.5 2.5 0 0 0 12.2 15.74L17.15 20.69A2.5 2.5 0 0 0 20.69 17.15ZM34.5 13.5L34.5 6.5A2.5 2.5 0 0 0 29.5 6.5L29.5 13.5A2.5 2.5 0 0 0 34.5 13.5ZM46.85 20.69L51.8 15.74A2.5 2.5 0 0 0 48.26 12.2L43.31 17.15A2.5 2.5 0 0 0 46.85 20.69Z", 1, false, "P"]],
        "microphone-sensitivity-high": [["M32 5A8 8 0 0 0 24 13V27A8 8 0 0 0 32 35H32A8 8 0 0 0 40 27V13A8 8 0 0 0 32 5Z M14.5 27A17.5 17.5 0 0 0 49.5 27A2.5 2.5 0 0 0 44.5 27A12.5 12.5 0 0 1 19.5 27A2.5 2.5 0 0 0 14.5 27ZM29.5 42L29.5 54A2.5 2.5 0 0 0 34.5 54L34.5 42A2.5 2.5 0 0 0 29.5 42ZM23 58L41 58A2.5 2.5 0 0 0 41 53L23 53A2.5 2.5 0 0 0 23 58Z M55.22 36.35A26.3 26.3 0 0 0 55.22 11.65A2.3 2.3 0 0 0 51.16 13.81A21.7 21.7 0 0 1 51.16 34.19A2.3 2.3 0 0 0 55.22 36.35ZM8.78 11.65A26.3 26.3 0 0 0 8.78 36.35A2.3 2.3 0 0 0 12.84 34.19A21.7 21.7 0 0 1 12.84 13.81A2.3 2.3 0 0 0 8.78 11.65Z", 1, false, "P"]],
        "microphone-sensitivity-muted": [["M32 5A8 8 0 0 0 24 13V27A8 8 0 0 0 32 35H32A8 8 0 0 0 40 27V13A8 8 0 0 0 32 5Z M14.5 27A17.5 17.5 0 0 0 49.5 27A2.5 2.5 0 0 0 44.5 27A12.5 12.5 0 0 1 19.5 27A2.5 2.5 0 0 0 14.5 27ZM29.5 42L29.5 54A2.5 2.5 0 0 0 34.5 54L34.5 42A2.5 2.5 0 0 0 29.5 42ZM23 58L41 58A2.5 2.5 0 0 0 41 53L23 53A2.5 2.5 0 0 0 23 58Z", 0.42, false, "P"], ["M9.15 10.69L51.15 56.69A2.5 2.5 0 0 0 54.85 53.31L12.85 7.31A2.5 2.5 0 0 0 9.15 10.69Z", 1, false, "R"]],
        "network-wireless-disabled": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 0.4, false, "P"], ["M8.56 12.94L51.56 55.94A2.75 2.75 0 0 0 55.44 52.06L12.44 9.06A2.75 2.75 0 0 0 8.56 12.94Z", 1, false, "R"]],
        "network-wireless-offline": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 0.4, false, "P"], ["M49 41.76L42.99 35.75L38.75 39.99L44.76 46L38.75 52.01L42.99 56.25L49 50.24L55.01 56.25L59.25 52.01L53.24 46L59.25 39.99L55.01 35.75Z", 1, false, "R"]],
        "network-wireless-signal-excellent": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 1, false, "P"]],
        "network-wireless-signal-good": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 1, false, "P"], ["M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z", 0.4, false, "P"]],
        "network-wireless-signal-none": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 0.4, false, "P"]],
        "network-wireless-signal-ok": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 1, false, "P"], ["M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z", 0.4, false, "P"]],
        "network-wireless-signal-weak": [["M44.02 39.98A17 17 0 0 0 19.98 39.98A3.5 3.5 0 0 0 24.93 44.93A10 10 0 0 1 39.07 44.93A3.5 3.5 0 0 0 44.02 39.98Z M52.15 31.85A28.5 28.5 0 0 0 11.85 31.85A3.5 3.5 0 0 0 16.8 36.8A21.5 21.5 0 0 1 47.2 36.8A3.5 3.5 0 0 0 52.15 31.85Z M60.28 23.72A40 40 0 0 0 3.72 23.72A3.5 3.5 0 0 0 8.67 28.67A33 33 0 0 1 55.33 28.67A3.5 3.5 0 0 0 60.28 23.72Z", 0.4, false, "P"], ["M26.6 52a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0 -10.8 0Z", 1, false, "P"]],
        "notifications": [["M32 7a4 4 0 0 1 4 4v1.2c7.6 1.8 13 8.6 13 16.8v9l4.4 6.6a2.6 2.6 0 0 1-2.2 4H12.8a2.6 2.6 0 0 1-2.2-4L15 38v-9c0-8.2 5.4-15 13-16.8V11a4 4 0 0 1 4-4z", 1, false, "P"], ["M25 51.5h14a7 7 0 0 1-14 0z", 0.5, false, "P"]],
        "notifications-disabled": [["M32 7a4 4 0 0 1 4 4v1.2c7.6 1.8 13 8.6 13 16.8v9l4.4 6.6a2.6 2.6 0 0 1-2.2 4H12.8a2.6 2.6 0 0 1-2.2-4L15 38v-9c0-8.2 5.4-15 13-16.8V11a4 4 0 0 1 4-4z", 0.4, false, "P"], ["M25 51.5h14a7 7 0 0 1-14 0z", 0.2, false, "P"], ["M7.23 10.77L53.23 56.77A2.5 2.5 0 0 0 56.77 53.23L10.77 7.23A2.5 2.5 0 0 0 7.23 10.77Z", 1, false, "R"]],
        "security-high": [["M32 5l22 8v17c0 14-9 24-22 29-13-5-22-15-22-29V13zM19.88 33.12L29.66 42.9L44.77 25.46A3 3 0 0 0 40.23 21.54L29.34 34.1L24.12 28.88A3 3 0 0 0 19.88 33.12Z", 1, true, "P"]],
        "security-low": [["M32 5l22 8v17c0 14-9 24-22 29-13-5-22-15-22-29V13zM32 10.6l16.8 6.1V30c0 11.2-6.9 19.4-16.8 23.6C22.1 49.4 15.2 41.2 15.2 30V16.7z", 1, true, "R"], ["M29 19.5L29 33A3 3 0 0 0 35 33L35 19.5A3 3 0 0 0 29 19.5ZM28.6 42a3.4 3.4 0 1 0 6.8 0a3.4 3.4 0 1 0 -6.8 0Z", 1, false, "R"]],
        "security-medium": [["M32 5l22 8v17c0 14-9 24-22 29-13-5-22-15-22-29V13zM32 10.6l16.8 6.1V30c0 11.2-6.9 19.4-16.8 23.6z", 1, true, "A"]],
        "weather-clear": [["M20.5 32a11.5 11.5 0 1 0 23 0a11.5 11.5 0 1 0 -23 0Z M50.5 34.5L57.5 34.5A2.5 2.5 0 0 0 57.5 29.5L50.5 29.5A2.5 2.5 0 0 0 50.5 34.5ZM43.31 46.85L48.26 51.8A2.5 2.5 0 0 0 51.8 48.26L46.85 43.31A2.5 2.5 0 0 0 43.31 46.85ZM29.5 50.5L29.5 57.5A2.5 2.5 0 0 0 34.5 57.5L34.5 50.5A2.5 2.5 0 0 0 29.5 50.5ZM17.15 43.31L12.2 48.26A2.5 2.5 0 0 0 15.74 51.8L20.69 46.85A2.5 2.5 0 0 0 17.15 43.31ZM13.5 29.5L6.5 29.5A2.5 2.5 0 0 0 6.5 34.5L13.5 34.5A2.5 2.5 0 0 0 13.5 29.5ZM20.69 17.15L15.74 12.2A2.5 2.5 0 0 0 12.2 15.74L17.15 20.69A2.5 2.5 0 0 0 20.69 17.15ZM34.5 13.5L34.5 6.5A2.5 2.5 0 0 0 29.5 6.5L29.5 13.5A2.5 2.5 0 0 0 34.5 13.5ZM46.85 20.69L51.8 15.74A2.5 2.5 0 0 0 48.26 12.2L43.31 17.15A2.5 2.5 0 0 0 46.85 20.69Z", 1, false, "A"]],
        "weather-clear-night": [["M47.43 42.76A20 20 0 1 1 28.02 15.02A17 17 0 0 0 47.43 42.76Z", 1, false, "P"], ["M48 8l1.8 4.2 4.2 1.8-4.2 1.8-1.8 4.2-1.8-4.2-4.2-1.8 4.2-1.8zM56 25l1.8 4.2 4.2 1.8-4.2 1.8-1.8 4.2-1.8-4.2-4.2-1.8 4.2-1.8z", 0.5, false, "P"]],
        "weather-few-clouds": [["M34.5 21a8.5 8.5 0 1 0 17 0a8.5 8.5 0 1 0 -17 0Z M56.5 23.1L61.5 23.1A2.1 2.1 0 0 0 61.5 18.9L56.5 18.9A2.1 2.1 0 0 0 56.5 23.1ZM51.06 32.03L54.6 35.57A2.1 2.1 0 0 0 57.57 32.6L54.03 29.06A2.1 2.1 0 0 0 51.06 32.03ZM34.94 9.97L31.4 6.43A2.1 2.1 0 0 0 28.43 9.4L31.97 12.94A2.1 2.1 0 0 0 34.94 9.97ZM45.1 7.5L45.1 2.5A2.1 2.1 0 0 0 40.9 2.5L40.9 7.5A2.1 2.1 0 0 0 45.1 7.5ZM54.03 12.94L57.57 9.4A2.1 2.1 0 0 0 54.6 6.43L51.06 9.97A2.1 2.1 0 0 0 54.03 12.94Z", 1, false, "A"], ["M12.48 56a8.6 8.6 0 0 1 -1.03 -17.11a12.04 12.04 0 0 1 22.88 -2.24A9.89 9.89 0 0 1 33.98 56Z", 1, false, "P"]],
        "weather-few-clouds-night": [["M55.46 22.66A12 12 0 1 1 43.81 6.01A10.2 10.2 0 0 0 55.46 22.66Z M12.48 56a8.6 8.6 0 0 1 -1.03 -17.11a12.04 12.04 0 0 1 22.88 -2.24A9.89 9.89 0 0 1 33.98 56Z", 1, false, "P"], ["M56.5 4.4l1.4 3.2 3.2 1.4 -3.2 1.4 -1.4 3.2 -1.4 -3.2 -3.2 -1.4 3.2 -1.4z", 0.5, false, "P"]],
        "weather-fog": [["M19.8 31.85a8.5 8.5 0 0 1 -1.02 -16.91a11.9 11.9 0 0 1 22.61 -2.21A9.78 9.78 0 0 1 41.05 31.85Z", 1, false, "P"], ["M10 36.5L54 36.5A2.5 2.5 0 0 1 54 41.5L10 41.5A2.5 2.5 0 0 1 10 36.5Z M7 45L43 45A2.5 2.5 0 0 1 43 50L7 50A2.5 2.5 0 0 1 7 45Z M21 53.5L57 53.5A2.5 2.5 0 0 1 57 58.5L21 58.5A2.5 2.5 0 0 1 21 53.5Z", 0.5, false, "P"]],
        "weather-overcast": [["M32.96 32.52a7.2 7.2 0 0 1 -0.86 -14.33a10.08 10.08 0 0 1 19.15 -1.87A8.28 8.28 0 0 1 50.96 32.52Z", 0.5, false, "P"], ["M16 54a10 10 0 0 1 -1.2 -19.9a14 14 0 0 1 26.6 -2.6A11.5 11.5 0 0 1 41 54Z", 1, false, "P"]],
        "weather-severe-alert": [["M29.4 10.5Q32 6 34.6 10.5L58.3 51.5Q60.9 56 55.7 56H8.3Q3.1 56 5.7 51.5Z M29.5 24L29.5 38A2.5 2.5 0 0 0 34.5 38L34.5 24A2.5 2.5 0 0 0 29.5 24Z M29.2 46a2.8 2.8 0 1 0 5.6 0a2.8 2.8 0 1 0 -5.6 0Z", 1, true, "A"]],
        "weather-showers": [["M18 41a10 10 0 0 1 -1.2 -19.9a14 14 0 0 1 26.6 -2.6A11.5 11.5 0 0 1 43 41Z", 1, false, "P"], ["M18.63 46.21L15.63 55.21A2.5 2.5 0 0 0 20.37 56.79L23.37 47.79A2.5 2.5 0 0 0 18.63 46.21ZM30.63 46.21L27.63 55.21A2.5 2.5 0 0 0 32.37 56.79L35.37 47.79A2.5 2.5 0 0 0 30.63 46.21ZM42.63 46.21L39.63 55.21A2.5 2.5 0 0 0 44.37 56.79L47.37 47.79A2.5 2.5 0 0 0 42.63 46.21Z", 1, false, "S"]],
        "weather-snow": [["M18 41a10 10 0 0 1 -1.2 -19.9a14 14 0 0 1 26.6 -2.6A11.5 11.5 0 0 1 43 41Z", 1, false, "P"], ["M19 44.8l1.8 4.4 4.4 1.8 -4.4 1.8 -1.8 4.4 -1.8 -4.4 -4.4 -1.8 4.4 -1.8zM32 46.3l1.8 4.4 4.4 1.8 -4.4 1.8 -1.8 4.4 -1.8 -4.4 -4.4 -1.8 4.4 -1.8zM45 44.8l1.8 4.4 4.4 1.8 -4.4 1.8 -1.8 4.4 -1.8 -4.4 -4.4 -1.8 4.4 -1.8z", 1, false, "S"]],
        "weather-storm": [["M18 40a10 10 0 0 1 -1.2 -19.9a14 14 0 0 1 26.6 -2.6A11.5 11.5 0 0 1 43 40Z", 1, false, "P"], ["M34 42L25.5 51.5L31.5 51.5L28.5 60.5L39 48.5L33 48.5Z", 1, false, "A"]],
        "weather-windy": [["M8 18.3L40 18.3A2.7 2.7 0 0 1 40 23.7L8 23.7A2.7 2.7 0 0 1 8 18.3Z M16 29.3L56 29.3A2.7 2.7 0 0 1 56 34.7L16 34.7A2.7 2.7 0 0 1 16 29.3Z M8 40.3L32 40.3A2.7 2.7 0 0 1 32 45.7L8 45.7A2.7 2.7 0 0 1 8 40.3Z", 1, false, "P"]]
    })
    readonly property var thingAlias: ({"audio-card": "audio-speakers", "audio-headset": "audio-headphones", "camera": "camera-web", "camera-photo": "camera-web", "camera-video": "camera-web", "computer-laptop": "computer", "display": "video-display", "drive-harddisk-solidstate": "drive-harddisk", "drive-harddisk-system": "drive-harddisk", "drive-harddisk-usb": "drive-removable-media", "drive-optical": "drive-removable-media", "drive-removable-media-usb": "drive-removable-media", "input-tablet": "input-touchpad", "media-flash-sd-mmc": "media-flash", "media-optical": "drive-removable-media", "media-removable": "drive-removable-media", "microphone": "audio-input-microphone", "smartphone": "phone", "tv": "video-display", "video-television": "video-display"})
    readonly property var things: ({
        "audio-headphones": "<path d=\"M76 140v-16a52 52 0 0 1 104 0v16\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\" stroke-linecap=\"round\"/><rect x=\"64\" y=\"130\" width=\"30\" height=\"50\" rx=\"13\" fill=\"url(#p)\"/><rect x=\"162\" y=\"130\" width=\"30\" height=\"50\" rx=\"13\" fill=\"url(#p)\"/><path d=\"M79 146v18M177 146v18\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"7\" stroke-linecap=\"round\"/>",
        "audio-input-microphone": "<rect x=\"108\" y=\"56\" width=\"40\" height=\"78\" rx=\"20\" fill=\"url(#p)\"/><path d=\"M118 84h20M118 100h20\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"7\" stroke-linecap=\"round\"/><path d=\"M92 118a36 36 0 0 0 72 0\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\" stroke-linecap=\"round\"/><path d=\"M128 156v26M106 184h44\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\" stroke-linecap=\"round\"/>",
        "audio-speakers": "<rect x=\"86\" y=\"58\" width=\"84\" height=\"132\" rx=\"17\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><circle cx=\"128\" cy=\"144\" r=\"24\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"8\"/><circle cx=\"128\" cy=\"144\" r=\"9\" fill=\"url(#p)\"/><circle cx=\"128\" cy=\"90\" r=\"10\" fill=\"url(#p)\"/>",
        "battery": "<rect x=\"60\" y=\"88\" width=\"124\" height=\"72\" rx=\"17\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><rect x=\"192\" y=\"110\" width=\"12\" height=\"28\" rx=\"5\" fill=\"url(#p)\"/><rect x=\"75\" y=\"103\" width=\"70\" height=\"42\" rx=\"7\" fill=\"url(#p)\"/>",
        "camera-web": "<path d=\"M104 190l10-26h28l10 26z\" fill=\"url(#p)\" opacity=\".85\"/><circle cx=\"128\" cy=\"112\" r=\"48\" fill=\"url(#p)\"/><circle cx=\"128\" cy=\"112\" r=\"32\" fill=\"#08070A\"/><circle cx=\"128\" cy=\"112\" r=\"20\" fill=\"#08070A\"/><circle cx=\"120\" cy=\"104\" r=\"5.5\" fill=\"#FFFFFF\" opacity=\".75\"/>",
        "computer": "<rect x=\"82\" y=\"78\" width=\"92\" height=\"66\" rx=\"11\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><rect x=\"96\" y=\"92\" width=\"64\" height=\"38\" rx=\"3\" fill=\"url(#v)\"/><path d=\"M64 166h128\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"12\" stroke-linecap=\"round\"/>",
        "drive-harddisk": "<rect x=\"72\" y=\"64\" width=\"112\" height=\"120\" rx=\"17\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><circle cx=\"128\" cy=\"112\" r=\"29\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"8\"/><circle cx=\"128\" cy=\"112\" r=\"8\" fill=\"url(#v)\"/><path d=\"M92 164h30\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"8\" stroke-linecap=\"round\"/><circle cx=\"162\" cy=\"164\" r=\"6.5\" fill=\"url(#p)\"/>",
        "drive-removable-media": "<rect x=\"64\" y=\"78\" width=\"128\" height=\"62\" rx=\"17\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><circle cx=\"92\" cy=\"109\" r=\"7.5\" fill=\"url(#p)\"/><path d=\"M114 109h54\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"8\" stroke-linecap=\"round\" opacity=\".5\"/><path d=\"M128 156l18 14h-36z\" fill=\"url(#v)\" stroke=\"url(#v)\" stroke-width=\"6\" stroke-linejoin=\"round\"/><path d=\"M108 186h40\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"9\" stroke-linecap=\"round\"/>",
        "input-keyboard": "<rect x=\"56\" y=\"84\" width=\"144\" height=\"82\" rx=\"15\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><circle cx=\"82\" cy=\"108\" r=\"5.5\" fill=\"url(#p)\"/><circle cx=\"105\" cy=\"108\" r=\"5.5\" fill=\"url(#p)\"/><circle cx=\"128\" cy=\"108\" r=\"5.5\" fill=\"url(#p)\"/><circle cx=\"151\" cy=\"108\" r=\"5.5\" fill=\"url(#p)\"/><circle cx=\"174\" cy=\"108\" r=\"5.5\" fill=\"url(#p)\"/><circle cx=\"82\" cy=\"126\" r=\"5.5\" fill=\"url(#p)\"/><circle cx=\"105\" cy=\"126\" r=\"5.5\" fill=\"url(#p)\"/><circle cx=\"128\" cy=\"126\" r=\"5.5\" fill=\"url(#p)\"/><circle cx=\"151\" cy=\"126\" r=\"5.5\" fill=\"url(#p)\"/><circle cx=\"174\" cy=\"126\" r=\"5.5\" fill=\"url(#p)\"/><path d=\"M102 146h52\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"9\" stroke-linecap=\"round\"/>",
        "input-mouse": "<rect x=\"90\" y=\"60\" width=\"76\" height=\"128\" rx=\"38\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><path d=\"M128 84v24\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"11\" stroke-linecap=\"round\"/>",
        "input-touchpad": "<rect x=\"62\" y=\"72\" width=\"132\" height=\"104\" rx=\"15\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><path d=\"M67 148h122M128 149v22\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"7\"/><circle cx=\"110\" cy=\"110\" r=\"20\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"5\" opacity=\".65\"/><circle cx=\"110\" cy=\"110\" r=\"10\" fill=\"url(#v)\"/>",
        "media-flash": "<path d=\"M92 64h56l28 28v78a14 14 0 0 1-14 14H92a14 14 0 0 1-14-14V78a14 14 0 0 1 14-14z\" fill=\"url(#p)\"/><path d=\"M100 80v20M116 80v20M132 80v20\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"8\" stroke-linecap=\"round\"/><rect x=\"94\" y=\"126\" width=\"68\" height=\"40\" rx=\"9\" fill=\"#08070A\"/>",
        "network-wired": "<path d=\"M128 104v20M86 146v-22h84v22\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><rect x=\"102\" y=\"64\" width=\"52\" height=\"40\" rx=\"10\" fill=\"url(#p)\"/><rect x=\"62\" y=\"146\" width=\"48\" height=\"38\" rx=\"10\" fill=\"url(#p)\"/><rect x=\"146\" y=\"146\" width=\"48\" height=\"38\" rx=\"10\" fill=\"url(#p)\"/>",
        "network-wireless": "<path d=\"M106.79 144.79A30 30 0 0 1 149.21 144.79\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"13\" stroke-linecap=\"round\"/><path d=\"M88.4 126.4A56 56 0 0 1 167.6 126.4\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"13\" stroke-linecap=\"round\"/><path d=\"M70.02 108.02A82 82 0 0 1 185.98 108.02\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"13\" stroke-linecap=\"round\"/><circle cx=\"128\" cy=\"166\" r=\"11\" fill=\"url(#p)\"/>",
        "phone": "<rect x=\"90\" y=\"58\" width=\"76\" height=\"132\" rx=\"17\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><rect x=\"103\" y=\"76\" width=\"50\" height=\"84\" rx=\"4\" fill=\"url(#v)\"/><path d=\"M118 174h20\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"7\" stroke-linecap=\"round\"/>",
        "printer": "<path d=\"M96 98V68h64v30\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\" stroke-linejoin=\"round\"/><rect x=\"64\" y=\"96\" width=\"128\" height=\"62\" rx=\"15\" fill=\"url(#p)\"/><circle cx=\"170\" cy=\"116\" r=\"6.5\" fill=\"#08070A\"/><path d=\"M92 140h72v38a8 8 0 0 1-8 8h-56a8 8 0 0 1-8-8z\" fill=\"url(#p)\" stroke=\"#08070A\" stroke-width=\"6\"/><path d=\"M106 156h44M106 170h28\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"6\" stroke-linecap=\"round\"/>",
        "video-display": "<rect x=\"64\" y=\"70\" width=\"128\" height=\"84\" rx=\"13\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><rect x=\"78\" y=\"84\" width=\"100\" height=\"56\" rx=\"4\" fill=\"url(#v)\"/><path d=\"M128 156v18M100 178h56\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\" stroke-linecap=\"round\"/>"
    })
    readonly property var appAlias: ({"accessories-calculator": "nyxus-calculator", "accessories-camera": "nyxus-camera", "accessories-text-editor": "nyxus-editor", "applets-screenshooter": "nyxus-screenshot", "chromium-browser": "chromium", "document-viewer": "nyxus-reader", "file-manager": "nyxus-files", "google-chrome": "chromium", "help-browser": "nyxus-help", "image-viewer": "nyxus-viewer", "internet-mail": "nyxus-mail", "internet-web-browser": "nyxus-browser", "mail-client": "nyxus-mail", "multimedia-audio-player": "nyxus-music", "multimedia-video-player": "nyxus-media", "nyxus-condition": "nyxus-shield", "nyxus-control": "nyxus-control-hub", "nyxus-sysmon-gtk": "nyxus-sysmon", "office-calendar": "nyxus-calendar", "preferences-desktop": "nyxus-settings", "preferences-desktop-font": "nyxus-fonts", "preferences-system": "nyxus-settings", "system-file-manager": "nyxus-files", "system-help": "nyxus-help", "system-software-install": "nyxus-store", "system-software-update": "nyxus-updates", "terminal": "nyxus-terminal", "text-editor": "nyxus-editor", "utilities-file-archiver": "nyxus-archive", "utilities-system-monitor": "nyxus-sysmon", "utilities-terminal": "nyxus-terminal", "web-browser": "nyxus-browser", "x-office-calendar": "nyxus-calendar"})
    readonly property var appThings: ({
        "chromium": "<circle cx=\"128\" cy=\"124\" r=\"56\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\"/><circle cx=\"128\" cy=\"124\" r=\"25\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\"/><path d=\"M128.00 99.00L178.11 99.00M149.65 136.50L124.60 179.90M106.35 136.50L81.29 93.10\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\"/>",
        "nyxus-archive": "<rect x=\"68\" y=\"72\" width=\"120\" height=\"36\" rx=\"11\" fill=\"url(#v)\"/><path d=\"M78 108h100v58a14 14 0 0 1-14 14H92a14 14 0 0 1-14-14z\" fill=\"url(#p)\"/><rect x=\"108\" y=\"124\" width=\"40\" height=\"13\" rx=\"6.5\" fill=\"#08070A\"/>",
        "nyxus-backup": "<path d=\"M178 124a50 50 0 1 1-18-38.4\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"11\" stroke-linecap=\"round\"/><path d=\"M166 62v28h-28\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"11\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M128 100v26l16 10\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"10\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>",
        "nyxus-browser": "<path d=\"M72 124h112M128 68c-24 16-24 96 0 112M128 68c24 16 24 96 0 112M82 96c28 12 64 12 92 0M82 152c28-12 64-12 92 0\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"7\" stroke-linecap=\"round\"/><circle cx=\"128\" cy=\"124\" r=\"56\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"8\"/>",
        "nyxus-calculator": "<rect x=\"80\" y=\"66\" width=\"96\" height=\"116\" rx=\"16\" fill=\"url(#p)\"/><rect x=\"94\" y=\"80\" width=\"68\" height=\"28\" rx=\"7\" fill=\"#08070A\"/><circle cx=\"104\" cy=\"130\" r=\"8\" fill=\"#08070A\"/><circle cx=\"128\" cy=\"130\" r=\"8\" fill=\"#08070A\"/><circle cx=\"152\" cy=\"130\" r=\"8\" fill=\"#08070A\"/><circle cx=\"104\" cy=\"158\" r=\"8\" fill=\"#08070A\"/><circle cx=\"128\" cy=\"158\" r=\"8\" fill=\"#08070A\"/><circle cx=\"152\" cy=\"158\" r=\"9\" fill=\"#08070A\"/>",
        "nyxus-calendar": "<rect x=\"70\" y=\"76\" width=\"116\" height=\"104\" rx=\"16\" fill=\"url(#p)\"/><path d=\"M70 92a16 16 0 0 1 16-16h84a16 16 0 0 1 16 16v16H70z\" fill=\"#08070A\"/><path d=\"M98 66v18M158 66v18\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\" stroke-linecap=\"round\"/><circle cx=\"98\" cy=\"130\" r=\"6.5\" fill=\"#08070A\"/><circle cx=\"128\" cy=\"130\" r=\"6.5\" fill=\"#08070A\"/><circle cx=\"158\" cy=\"130\" r=\"6.5\" fill=\"#08070A\"/><circle cx=\"98\" cy=\"156\" r=\"6.5\" fill=\"#08070A\"/><circle cx=\"128\" cy=\"156\" r=\"6.5\" fill=\"#08070A\"/><circle cx=\"158\" cy=\"156\" r=\"8.5\" fill=\"#08070A\"/>",
        "nyxus-camera": "<path d=\"M84 92h14l8-12a8 8 0 0 1 6.6-3.6h30.8a8 8 0 0 1 6.6 3.6l8 12h14a14 14 0 0 1 14 14v52a14 14 0 0 1-14 14H84a14 14 0 0 1-14-14v-52a14 14 0 0 1 14-14z\" fill=\"url(#p)\"/><circle cx=\"128\" cy=\"130\" r=\"27\" fill=\"#08070A\"/><circle cx=\"128\" cy=\"130\" r=\"18\" fill=\"#08070A\"/><circle cx=\"121\" cy=\"123\" r=\"5\" fill=\"#FFFFFF\" opacity=\".75\"/>",
        "nyxus-clipboard": "<path d=\"M86 66h84a14 14 0 0 1 14 14v92a14 14 0 0 1-14 14H86a14 14 0 0 1-14-14V80a14 14 0 0 1 14-14z\" fill=\"url(#p)\"/><path d=\"M106 52h44a8 8 0 0 1 8 8v12a8 8 0 0 1-8 8h-44a8 8 0 0 1-8-8V60a8 8 0 0 1 8-8z\" fill=\"url(#v)\"/><path d=\"M92 108h72M92 130h72M92 152h44\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"8\" stroke-linecap=\"round\"/>",
        "nyxus-clock": "<circle cx=\"128\" cy=\"124\" r=\"55\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><path d=\"M128 78v8M128 162v8M82 124h8M166 124h8\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"7\" stroke-linecap=\"round\" opacity=\".6\"/><path d=\"M128 94v30l22 14\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><circle cx=\"128\" cy=\"124\" r=\"8\" fill=\"#08070A\"/>",
        "nyxus-control-hub": "<path d=\"M74 92h108M74 124h108M74 156h108\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\" stroke-linecap=\"round\" opacity=\".35\"/><path d=\"M74 92h66M74 124h30M74 156h84\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\" stroke-linecap=\"round\"/><circle cx=\"140\" cy=\"92\" r=\"13\" fill=\"url(#p)\" stroke=\"url(#p)\" stroke-width=\"5\"/><circle cx=\"104\" cy=\"124\" r=\"13\" fill=\"url(#p)\" stroke=\"url(#p)\" stroke-width=\"5\"/><circle cx=\"158\" cy=\"156\" r=\"13\" fill=\"url(#p)\" stroke=\"url(#p)\" stroke-width=\"5\"/>",
        "nyxus-editor": "<path d=\"M150 74l32 32-70 70-40 8 8-40z\" fill=\"url(#p)\"/><path d=\"M138 86l32 32 12-12-32-32z\" fill=\"#08070A\"/><path d=\"M72 184l15-3-12-12z\" fill=\"#08070A\"/><path d=\"M126 184h58\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\" stroke-linecap=\"round\" opacity=\".6\"/>",
        "nyxus-files": "<path d=\"M70 92a12 12 0 0 1 12-12h28a12 12 0 0 1 9 4l9 10h46a12 12 0 0 1 12 12v8H70z\" fill=\"url(#v)\"/><rect x=\"70\" y=\"106\" width=\"116\" height=\"66\" rx=\"13\" fill=\"url(#p)\"/><rect x=\"88\" y=\"146\" width=\"40\" height=\"8\" rx=\"4\" fill=\"#08070A\"/>",
        "nyxus-fonts": "<path d=\"M82 174l38-98h16l38 98\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"12\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M100 144h56\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"11\" stroke-linecap=\"round\"/><rect x=\"119\" y=\"64\" width=\"18\" height=\"18\" rx=\"4\" fill=\"#08070A\"/><rect x=\"74\" y=\"166\" width=\"16\" height=\"16\" rx=\"4\" fill=\"url(#p)\"/><rect x=\"166\" y=\"166\" width=\"16\" height=\"16\" rx=\"4\" fill=\"url(#p)\"/>",
        "nyxus-help": "<circle cx=\"128\" cy=\"124\" r=\"55\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><path d=\"M110 106a18 18 0 1 1 28 15c-7 5-10 9-10 17\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"11\" stroke-linecap=\"round\"/><circle cx=\"128\" cy=\"158\" r=\"7.5\" fill=\"url(#v)\"/>",
        "nyxus-launcher": "<rect x=\"72\" y=\"68\" width=\"26\" height=\"26\" rx=\"8\" fill=\"url(#p)\"/><rect x=\"115\" y=\"68\" width=\"26\" height=\"26\" rx=\"8\" fill=\"url(#p)\"/><rect x=\"158\" y=\"68\" width=\"26\" height=\"26\" rx=\"8\" fill=\"url(#p)\"/><rect x=\"72\" y=\"111\" width=\"26\" height=\"26\" rx=\"8\" fill=\"url(#p)\"/><rect x=\"115\" y=\"111\" width=\"26\" height=\"26\" rx=\"8\" fill=\"url(#v)\"/><rect x=\"158\" y=\"111\" width=\"26\" height=\"26\" rx=\"8\" fill=\"url(#p)\"/><rect x=\"72\" y=\"154\" width=\"26\" height=\"26\" rx=\"8\" fill=\"url(#p)\"/><rect x=\"115\" y=\"154\" width=\"26\" height=\"26\" rx=\"8\" fill=\"url(#p)\"/><rect x=\"158\" y=\"154\" width=\"26\" height=\"26\" rx=\"8\" fill=\"url(#p)\"/>",
        "nyxus-mail": "<rect x=\"66\" y=\"82\" width=\"124\" height=\"86\" rx=\"14\" fill=\"url(#p)\"/><path d=\"M76 96l44 34a13 13 0 0 0 16 0l44-34\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"10\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>",
        "nyxus-media": "<rect x=\"66\" y=\"72\" width=\"124\" height=\"82\" rx=\"16\" fill=\"url(#p)\"/><path d=\"M116 95v36a4 4 0 0 0 6 3.4l30-18a4 4 0 0 0 0-6.8l-30-18a4 4 0 0 0-6 3.4z\" fill=\"#08070A\"/><path d=\"M72 176h112\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"8\" stroke-linecap=\"round\" opacity=\".35\"/><path d=\"M72 176h46\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"8\" stroke-linecap=\"round\"/><circle cx=\"118\" cy=\"176\" r=\"9\" fill=\"url(#p)\"/>",
        "nyxus-music": "<path d=\"M108 86l64-14v22l-64 14z\" fill=\"url(#p)\"/><path d=\"M108 90v72M172 76v72\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\" stroke-linecap=\"round\"/><ellipse cx=\"93\" cy=\"164\" rx=\"20\" ry=\"15\" fill=\"url(#p)\" transform=\"rotate(-18 93 164)\"/><ellipse cx=\"157\" cy=\"150\" rx=\"20\" ry=\"15\" fill=\"url(#p)\" transform=\"rotate(-18 157 150)\"/>",
        "nyxus-notes": "<path d=\"M82 70h66l32 32v64a14 14 0 0 1-14 14H82a14 14 0 0 1-14-14V84a14 14 0 0 1 14-14z\" fill=\"url(#p)\"/><path d=\"M148 70l32 32h-20a12 12 0 0 1-12-12z\" fill=\"#08070A\"/><path d=\"M88 116h46M88 138h72M88 160h44\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"8\" stroke-linecap=\"round\"/>",
        "nyxus-phone": "<rect x=\"88\" y=\"62\" width=\"80\" height=\"124\" rx=\"17\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><path d=\"M118 168h20\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"8\" stroke-linecap=\"round\"/><path d=\"M112 116a22 22 0 0 1 32 0M103 104a35 35 0 0 1 50 0\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"8\" stroke-linecap=\"round\"/><circle cx=\"128\" cy=\"134\" r=\"8\" fill=\"url(#v)\"/>",
        "nyxus-reader": "<path d=\"M128 92c-14-10-34-14-56-12v84c22-2 42 2 56 12z\" fill=\"url(#p)\"/><path d=\"M128 92c14-10 34-14 56-12v84c-22-2-42 2-56 12z\" fill=\"url(#p)\" opacity=\".8\"/><path d=\"M150 82v42l10-8 10 8V79z\" fill=\"#08070A\"/>",
        "nyxus-screenshot": "<path d=\"M72 100V86a12 12 0 0 1 12-12h14M158 74h14a12 12 0 0 1 12 12v14M184 148v14a12 12 0 0 1-12 12h-14M98 174H84a12 12 0 0 1-12-12v-14\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\" stroke-linecap=\"round\"/><circle cx=\"128\" cy=\"124\" r=\"21\" fill=\"url(#p)\" stroke=\"url(#p)\" stroke-width=\"7\"/>",
        "nyxus-settings": "<path d=\"M170.5 112.61L186.35 115.28A59 59 0 0 1 186.35 132.72L170.5 135.39A44 44 0 0 1 166.11 146L166.11 146L175.43 159.09A59 59 0 0 1 163.09 171.43L150 162.11A44 44 0 0 1 139.39 166.5L139.39 166.5L136.72 182.35A59 59 0 0 1 119.28 182.35L116.61 166.5A44 44 0 0 1 106 162.11L106 162.11L92.91 171.43A59 59 0 0 1 80.57 159.09L89.89 146A44 44 0 0 1 85.5 135.39L85.5 135.39L69.65 132.72A59 59 0 0 1 69.65 115.28L85.5 112.61A44 44 0 0 1 89.89 102L89.89 102L80.57 88.91A59 59 0 0 1 92.91 76.57L106 85.89A44 44 0 0 1 116.61 81.5L116.61 81.5L119.28 65.65A59 59 0 0 1 136.72 65.65L139.39 81.5A44 44 0 0 1 150 85.89L150 85.89L163.09 76.57A59 59 0 0 1 175.43 88.91L166.11 102A44 44 0 0 1 170.5 112.61ZM108 124a20 20 0 1 0 40 0a20 20 0 1 0 -40 0Z\" fill=\"url(#p)\" fill-rule=\"evenodd\"/><circle cx=\"128\" cy=\"124\" r=\"9\" fill=\"url(#v)\"/>",
        "nyxus-shield": "<path d=\"M128 64l52 19v40c0 33-22 55-52 65-30-10-52-32-52-65V83z\" fill=\"url(#p)\" stroke=\"url(#p)\" stroke-width=\"8\" stroke-linejoin=\"round\"/><path d=\"M104 124l18 18 32-36\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"12\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>",
        "nyxus-store": "<path d=\"M104 104V92a24 24 0 0 1 48 0v12\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"10\" stroke-linecap=\"round\"/><path d=\"M80 100h96l8 70a12 12 0 0 1-12 13H84a12 12 0 0 1-12-13z\" fill=\"url(#p)\"/><path d=\"M128 120v34M112 140l16 16 16-16\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"10\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>",
        "nyxus-sysmon": "<rect x=\"66\" y=\"76\" width=\"124\" height=\"96\" rx=\"18\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><path d=\"M84 130h18l10-24 16 44 12-30 8 10h24\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"9\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>",
        "nyxus-terminal": "<rect x=\"66\" y=\"78\" width=\"124\" height=\"92\" rx=\"16\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"10\"/><path d=\"M90 106l20 18-20 18\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"11\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/><path d=\"M124 144h36\" fill=\"none\" stroke=\"url(#p)\" stroke-width=\"11\" stroke-linecap=\"round\"/>",
        "nyxus-updates": "<circle cx=\"128\" cy=\"124\" r=\"53\" fill=\"url(#p)\" stroke=\"url(#p)\" stroke-width=\"8\"/><path d=\"M128 152V98M106 118l22-22 22 22\" fill=\"none\" stroke=\"#08070A\" stroke-width=\"12\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>",
        "nyxus-viewer": "<rect x=\"66\" y=\"78\" width=\"124\" height=\"92\" rx=\"16\" fill=\"url(#p)\"/><path d=\"M78 160l30-38 22 24 14-14 34 28z\" fill=\"#08070A\"/><circle cx=\"158\" cy=\"104\" r=\"10\" fill=\"#08070A\"/>",
        "nyxus-weather": "<path d=\"M150 60v10M186 74l-7 7M196 108h-10\" fill=\"none\" stroke=\"url(#v)\" stroke-width=\"8\" stroke-linecap=\"round\"/><circle cx=\"150\" cy=\"104\" r=\"27\" fill=\"url(#v)\"/><path d=\"M96 180a26 26 0 0 1-3-51.8 34 34 0 0 1 65-7A30 30 0 0 1 166 180z\" fill=\"url(#p)\"/>"
    })
    // T0165:TABLES:END
    // T-0185 (the owner, 2026-12-24: "pure white monochrome icons everywhere", colour "strictly for live status"): a tone
    // is ONE flat colour, and white is #FFFFFF. The pearl ran to a lavender foot and there was a plum; both are gone
    // from the theme's files. What is left says something: E something is happening now (a battery that is charging),
    // A look out, R off or wrong, and S for the rain and snow of a real weather reading. Three entries each, because
    // the painter runs a gradient.
    readonly property var strong: ({
        P: ["#FFFFFF", "#FFFFFF", "#FFFFFF"],      // white
        E: ["#03F287", "#03F287", "#03F287"],      // emerald
        S: ["#31A6FF", "#31A6FF", "#31A6FF"],      // sapphire
        A: ["#FFBB12", "#FFBB12", "#FFBB12"],      // amber
        R: ["#FF5793", "#FF5793", "#FF5793"]       // rose
    })

    // In colour on the ice look. "White app icons" (Appearance) turns every sign back to the one ink of its surface, and
    // Magma keeps its house drawings: there tint() and thing() answer "nothing", and each caller draws what it drew.
    readonly property bool colour: !Theme.lookMagma && !Theme.whiteIcons
    // A table's own entry, or undefined: a name can come from outside (a tray app names its icon), and "constructor"
    // or "toString" must not find what every object carries.
    function _own(table, key) { return Object.prototype.hasOwnProperty.call(table, key) ? table[key] : undefined; }
    function tint(name) {
        if (!li.colour) return null;
        var s = String(name || "");
        var t = li._own(li.tints, s);
        if (t === undefined && li._own(li.signAlias, s) !== undefined) t = li._own(li.tints, li.signAlias[s]);
        return t === undefined ? null : t;
    }
    // One stop of a tone, "#AARRGGBB": i = 0 light, 1 body, 2 deep; `lit` (the pointer is on the sign) lifts it a third
    // of the way to white, so a sign at full strength still answers the pointer; `opacity` is the group's own dimming.
    function stop(tone, i, lit, opacity) {
        var c = (li._own(li.strong, String(tone)) || li.strong.P)[i === 0 || i === 2 ? i : 1], out = "#", a = Math.round(255 * Math.max(0, Math.min(1, opacity === undefined ? 1 : opacity)));
        out += (a < 16 ? "0" : "") + a.toString(16);
        for (var k = 1; k < 7; k += 2) {
            var v = parseInt(c.substring(k, k + 2), 16);
            if (lit) v = Math.round(v + (255 - v) * 0.34);
            out += (v < 16 ? "0" : "") + v.toString(16);
        }
        return out;
    }
    // The theme's name for the shell's own name of a sign ("" where the theme draws none): see houseSign above.
    function signName(house) {
        var n = li._own(li.houseSign, String(house || ""));
        return n === undefined ? "" : n;
    }
    function batteryName(percent, charging) { return "battery-level-" + li.batteryStep(percent) + (charging ? "-charging" : ""); }
    function wifiName(on, joined, percent) {
        if (!on) return "network-wireless-disabled";
        if (!joined) return "network-wireless-offline";
        var p = Number(percent) || 0;
        return "network-wireless-signal-" + (p < 1 ? "none" : p >= 78 ? "excellent" : p >= 55 ? "good" : p >= 30 ? "ok" : "weak");
    }
    function volumeName(level, muted) { return "audio-volume-" + (muted ? "muted" : level < 0.34 ? "low" : level < 0.67 ? "medium" : "high"); }
    // T-0171: which sky a kind of weather is (the Weather app's kinds: clear, partly, cloud, fog, drizzle, rain,
    // heavyrain, sleet, snow, storm), by day and by night. Anything else is the plain overcast sky.
    function weatherName(kind, day) {
        var k = String(kind || ""), night = day === false;
        if (k === "clear") return night ? "weather-clear-night" : "weather-clear";
        if (k === "partly") return night ? "weather-few-clouds-night" : "weather-few-clouds";
        if (k === "rain" || k === "heavyrain" || k === "drizzle") return "weather-showers";
        if (k === "snow" || k === "sleet") return "weather-snow";
        if (k === "storm") return "weather-storm";
        if (k === "fog") return "weather-fog";
        if (k === "wind") return "weather-windy";
        return "weather-overcast";
    }

    // ---- A SMALL SIGN, the one painter of it: LookIcons.Sign { name: ...; ink: ...; box: 16 } ------------------------
    // There is one painter. The bar's status row (Vitals), the Control Center and its flyouts (FlyCard's Glyph) and the
    // volume and brightness pop-up (OsdCard) all draw a sign through it, and it asks this file what the sign is and
    // which colours it has:
    //   in colour     tint(name): the theme's colour status icon as up to three groups, each filled with one of the six
    //                 strong tones, top to bottom as the theme's file runs its gradient;
    //   in one ink    sign(name): the one-colour twin, filled in `ink`. That is what is drawn for a name the theme has
    //                 no colour icon of (the action glyphs: controls stay quiet), with `plain` set (a sign on a filled
    //                 or coloured button keeps the ink that reads there), and with "White app icons" on.
    // On Magma both answer "nothing" and it draws nothing: the caller shows its house drawing there (`drawn` says which).
    // A Shape and nothing else: no picture is loaded, no texture, no effect, no animation. It is sharp at any scale,
    // right in the first frame, and a change of state, of ink or of the pointer is a change of fill. `lit` (the pointer
    // is on it) lifts the tones a third of the way to white; in one ink the caller changes `ink` as it always did.
    // (It is an inline part of this file, not a file of its own: the painter and its colours are one file.)
    component Sign: Shape {
        id: sg
        property string name: ""              // the theme's name: "bluetooth-active", LookIcons.wifiName(...), ...
        property color ink: "white"           // the surface's own ink, for the one-colour drawing
        property real box: 16
        property bool lit: false
        property bool plain: false
        readonly property var tint: sg.plain ? null : LookIcons.tint(sg.name)
        readonly property var art: sg.tint !== null ? sg.tint : LookIcons.sign(sg.name)
        readonly property bool drawn: sg.art !== null
        width: box; height: box
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer
        readonly property size k: Qt.size(sg.box / 64, sg.box / 64)
        // the theme's status icons run their gradient from 6 to 58 of the 64 units, straight down
        readonly property real gTop: sg.box * 6 / 64
        readonly property real gEnd: sg.box * 58 / 64
        function d(i) { return sg.art && sg.art.length > i ? sg.art[i][0] : ""; }
        function c(i) { return sg.art && sg.art.length > i && sg.tint === null ? Qt.rgba(sg.ink.r, sg.ink.g, sg.ink.b, sg.ink.a * sg.art[i][1]) : "transparent"; }
        function r(i) { return sg.art && sg.art.length > i && sg.art[i][2] ? ShapePath.OddEvenFill : ShapePath.WindingFill; }
        function has(i) { return sg.tint !== null && sg.tint.length > i; }
        function s(i, at) { return sg.has(i) ? LookIcons.stop(sg.tint[i][3], at, sg.lit, sg.tint[i][1]) : "transparent"; }
        LinearGradient { id: g0; x1: 0; y1: sg.gTop; x2: 0; y2: sg.gEnd
            GradientStop { position: 0; color: sg.s(0, 0) } GradientStop { position: 0.5; color: sg.s(0, 1) } GradientStop { position: 1; color: sg.s(0, 2) } }
        LinearGradient { id: g1; x1: 0; y1: sg.gTop; x2: 0; y2: sg.gEnd
            GradientStop { position: 0; color: sg.s(1, 0) } GradientStop { position: 0.5; color: sg.s(1, 1) } GradientStop { position: 1; color: sg.s(1, 2) } }
        LinearGradient { id: g2; x1: 0; y1: sg.gTop; x2: 0; y2: sg.gEnd
            GradientStop { position: 0; color: sg.s(2, 0) } GradientStop { position: 0.5; color: sg.s(2, 1) } GradientStop { position: 1; color: sg.s(2, 2) } }
        ShapePath { strokeColor: "transparent"; fillColor: sg.c(0); fillGradient: sg.has(0) ? g0 : null; fillRule: sg.r(0); scale: sg.k; PathSvg { path: sg.d(0) } }
        ShapePath { strokeColor: "transparent"; fillColor: sg.c(1); fillGradient: sg.has(1) ? g1 : null; fillRule: sg.r(1); scale: sg.k; PathSvg { path: sg.d(1) } }
        ShapePath { strokeColor: "transparent"; fillColor: sg.c(2); fillGradient: sg.has(2) ? g2 : null; fillRule: sg.r(2); scale: sg.k; PathSvg { path: sg.d(2) } }
        ShapePath { strokeColor: "transparent"; fillColor: sg.c(3); fillRule: sg.r(3); scale: sg.k; PathSvg { path: sg.d(3) } }
    }

    // ---- a device without its plate ----
    // Names other icon sets use for a thing this theme draws: an input method's keyboard, KDE Connect's phone. A name
    // ending in * is a beginning; the others are whole names. (Things, not apps: an app's icon is found by its desktop entry.)
    readonly property var otherThing: ({ "kdeconnect*": "phone", "fcitx": "input-keyboard", "fcitx-kbd": "input-keyboard",
                                        "ibus-keyboard": "input-keyboard", "keyboard": "input-keyboard" })
    // The theme's device for an icon name ("input-keyboard-symbolic" -> "input-keyboard"), or "": not a name, not a
    // device, or colour is off.
    function thingName(icon) {
        if (!li.colour) return "";
        var s = String(icon || "").toLowerCase();
        if (s === "" || s.length > 96 || !/^[a-z0-9][a-z0-9._+-]*$/.test(s)) return "";
        if (s.length > 9 && s.substring(s.length - 9) === "-symbolic") s = s.substring(0, s.length - 9);
        if (li._own(li.thingAlias, s) !== undefined) s = li.thingAlias[s];
        if (li._own(li.things, s) !== undefined) return s;
        for (var k in li.otherThing) {
            var star = k.charAt(k.length - 1) === "*";
            if (star ? s.indexOf(k.substring(0, k.length - 1)) === 0 : s === k) return li.otherThing[k];
        }
        return "";
    }
    // Its picture: the square of the device file that holds the drawing (192 of the 256 units, so a keyboard is 18 px
    // wide in a 22 px tray box and stands as large as the status signs beside it), no plate. "" for a name that is not there.
    // T-0185: a device is white (the theme's files are: a body in white, a second part at half strength, a mark cut in
    // the tile's black), so there is no silver or pearl to choose and the third argument of thing() says nothing any
    // more. `lit` (the pointer is on it) brings the second parts up from half strength.
    function thingSvg(name, lit) {
        var f = li._own(li.things, String(name || ""));
        if (f === undefined) return "";
        var g = ' gradientUnits="userSpaceOnUse" x1="0" y1="58" x2="0" y2="198"><stop offset="0" stop-color="#FFFFFF" stop-opacity="', half = lit ? "0.72" : "0.5";
        var defs = '<linearGradient id="p"' + g + '1"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="1"/></linearGradient>'
                 + '<linearGradient id="v"' + g + half + '"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="' + half + '"/></linearGradient>';
        return '<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192" viewBox="32 28 192 192"><defs>' + defs + '</defs>' + f + '</svg>';
    }
    function thing(name, lit, colour) {
        var s = li.thingSvg(name, lit === true);
        return s === "" ? "" : "data:image/svg+xml;utf8," + encodeURIComponent(s);
    }
    // ---- an app of ours without its plate (T-0185) ----
    // The owner, 2026-12-24: in the dock and the tray "use bare white icons with no tile". The theme's name for an app's
    // icon whose drawing the table carries ("file-manager" -> "nyxus-files"), or "": another maker's app, or Magma (its
    // dock is what it was). And its picture: the same square of the file as a device's, so a sign is as large and
    // stands where it did on its plate.
    function appName(icon) {
        if (Theme.lookMagma) return "";
        var s = String(icon || "");
        if (s === "" || s.length > 96) return "";
        if (li._own(li.appAlias, s) !== undefined) s = li.appAlias[s];
        return li._own(li.appThings, s) !== undefined ? s : "";
    }
    function appThing(name, lit) {
        var f = li._own(li.appThings, String(name || ""));
        if (f === undefined) return "";
        var g = ' gradientUnits="userSpaceOnUse" x1="0" y1="58" x2="0" y2="198"><stop offset="0" stop-color="#FFFFFF" stop-opacity="', half = lit === true ? "0.72" : "0.5";
        return "data:image/svg+xml;utf8," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192" viewBox="32 28 192 192"><defs>'
            + '<linearGradient id="p"' + g + '1"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="1"/></linearGradient>'
            + '<linearGradient id="v"' + g + half + '"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="' + half + '"/></linearGradient></defs>' + f + '</svg>');
    }
    // Where that square goes in a tile of `size`: the part of fit()'s rectangle the square is, on whole pixels.
    function bareFit(url, size) {
        var r = li.fit(url, size), k = r.width / 256;
        return Qt.rect(Math.round(r.x + 32 * k), Math.round(r.y + 28 * k), Math.round(192 * k), Math.round(192 * k));
    }

    // ---- the tray: an app's own icon in place of a plain one-colour picture ----
    // Is this picture (RGBA bytes, as a canvas hands them out) one plain colour without a hue: white, grey or black
    // pixels on nothing? Then it is a mark the host is meant to dress, and the tray shows the app's own icon. A picture
    // with any part in a colour (an unread dot, a red recording light, a badge) carries a state and stays as it is sent;
    // so does an empty one.
    function plainPicture(px, count) {
        var n = Math.min(Number(count) || 0, px ? px.length : 0), seen = 0, lo = 255, hi = 0;
        for (var i = 0; i + 3 < n; i += 4) {
            var a = px[i + 3];
            if (a < 40) continue;
            var r = px[i], g = px[i + 1], b = px[i + 2], mx = Math.max(r, g, b), mn = Math.min(r, g, b);
            if (mx - mn > 28) return false;                 // a hue
            seen++; if (mx < lo) lo = mx; if (mx > hi) hi = mx;
        }
        return seen >= 12 && hi - lo <= 96;                 // one tone (its soft edges apart), and there is a picture
    }
    // The word a tray item is known by, from its id: "Claude_status_icon_1" -> "claude". "" when the id names no app:
    // a toolkit's or a runtime's own word (see genericWord) is what a program sends when it never set a name.
    function trayWord(id) {
        var s = String(id || "").toLowerCase();
        if (s.length > 96) return "";
        s = s.replace(/[ _-]*(status[ _-]*notifier[ _-]*item|status[ _-]*icon|tray[ _-]*icon|indicator|tray|applet)[ _-]*\d*$/, "").replace(/^\s+|\s+$/g, "");
        return li.genericWord(s) ? "" : s;
    }
    // Words that are NO name of an app: the toolkit, runtime or tray plumbing a program is built on. Chromium's built-in
    // tray name is "chrome_status_icon_N" for EVERY program made with it (Discord, Slack, an Electron app, the browser
    // itself), so "chrome" would hand them all the browser's icon. Whole words only: "chromium-browser" is an app's own
    // word. No app is named here: this is a list of what is NOT an app.
    readonly property var genericWords: ["chrome", "chromium", "electron", "cef", "nwjs", "nw", "node", "nodejs", "webview", "webkit", "tauri", "flutter",
        "qt", "qt5", "qt6", "gtk", "gtk2", "gtk3", "gtk4", "tk", "java", "javaw", "openjdk", "python", "python2", "python3", "perl", "ruby", "mono", "dotnet", "gjs",
        "wine", "wine64", "wineserver", "wine-preloader", "wine64-preloader", "explorer", "explorer.exe", "proton", "sh", "bash", "env",
        "indicator", "appindicator", "libappindicator", "ayatana", "tray", "systray", "trayicon", "status", "statusicon", "statusnotifieritem", "notifier", "sni",
        "xembed", "xembedsniproxy", "snixembed", "icon", "app", "application", "program", "main", "window", "client", "default", "unknown", "untitled", "none", "null", "undefined"]
    function genericWord(word) {
        var s = String(word || "").toLowerCase().replace(/^\s+|\s+$/g, "");
        if (s === "") return true;
        if (li.genericWords.indexOf(s) >= 0) return true;
        if (/^(electron|python|java|qt|gtk|wine)[ _.-]?\d+(\.\d+)*$/.test(s)) return true;      // electron33, python3.14
        if (/^[a-z0-9]+[ _-]app[ _-]\d+$/.test(s)) return true;                                  // "<runner>_app_<number>": a thing another program runs
        if (/^org\.(kde|freedesktop|ayatana)\.statusnotifier/.test(s)) return true;               // the tray's own bus name
        if (/^:?\d[\d.:_-]*$/.test(s)) return true;                                              // a number, a bus address
        if (/^sni[ _-]?\d+$/.test(s)) return true;
        return false;
    }
    // What a title may be asked by: the WHOLE title, never a part of it ("Acme Sync - Files" is not the Files app),
    // and not when it is a toolkit's word. (The system's own apps have everyday names, "Files", "Mail", "Clock": they
    // are never found by a name at all, see appIconOf.)
    function titleWords(title) {
        var t = String(title || "").toLowerCase().replace(/^\s+|\s+$/g, "");
        if (t.length < 2 || t.length > 96 || li.genericWord(t)) return [];
        return [t];
    }
    // The icon of the app a tray item belongs to, by desktop entry: the entry whose file name, window class or name IS
    // the item's word, in that order of trust. "" when no entry answers, when two entries with different icons answer
    // alike, or when the entry names no icon: the item then keeps the picture its app sends. NO APP EVER GETS ANOTHER
    // APP'S ICON, so:
    //   - an id that names something is the only thing asked: if no entry answers to it, the title is NOT tried (an
    //     unknown program titled "Files" is not the Files app);
    //   - the title is asked only when the id names nothing (empty, or a toolkit's own word), only as a WHOLE, and
    //     only when exactly ONE entry answers to it. In every other case the item keeps the picture its app sends;
    //   - one of the SYSTEM'S OWN entries (nyxus-*) is never found by a name: not by the item's title and not by an
    //     id that is only a word ("files", "clock-indicator"). Their names are everyday words that any program may
    //     carry. Ours answer only to their own exact id ("nyxus-files").
    // `entries` is DesktopEntries.applications.values.
    function appIconOf(entries, id, title) {
        var own = li.trayWord(id);
        var words = own.length >= 2 && own.length <= 96 ? [own] : own.length === 0 ? li.titleWords(title) : [];
        if (!entries) return "";
        function tail(s) { var i = s.lastIndexOf("."); return i >= 0 ? s.substring(i + 1) : s; }
        var best = 9, icons = [], hits = 0, byTitle = own.length === 0;
        var exact = String(id || "").toLowerCase().replace(/^\s+|\s+$/g, "");
        if (exact.length > 96) exact = "";
        for (var e = 0; e < entries.length; e++) {
            var d = entries[e];
            if (!d || !d.icon) continue;
            var did = String(d.id || "").toLowerCase(), cls = String(d.startupClass || "").toLowerCase(), nm = String(d.name || "").toLowerCase();
            var rank = 9;
            if (did.indexOf("nyxus-") === 0 || String(d.icon).toLowerCase().indexOf("nyxus-") === 0) {
                if (exact === "" || exact !== did) continue;      // ours: by its own exact id, never by a name
                rank = 1;
            }
            else for (var w = 0; w < words.length; w++) {
                var x = words[w];
                if (x === did || x === tail(did)) rank = Math.min(rank, 1);
                else if (cls !== "" && (x === cls || x === tail(cls))) rank = Math.min(rank, 2);
                else if (x === nm) rank = Math.min(rank, 3);
            }
            if (rank > best) continue;
            if (rank < best) { best = rank; icons = []; hits = 0; }
            hits++;
            if (icons.indexOf(String(d.icon)) < 0) icons.push(String(d.icon));
        }
        return best < 9 && icons.length === 1 && (!byTitle || hits === 1) ? icons[0] : "";
    }

    // ---- T-0171: a thing in a row, in its own colour ---------------------------------------------------------------
    // Owner, 2026-12-23: "anywhere those little icons are they will be the same throughout my system". Files already
    // shows a folder, a sheet, a drive as the theme draws them (entryArt). Start, the menus, the notices and the apps
    // ask here for the same pictures, so a thing is one picture in every place.
    // The kinds of file by ending, as files-io.py lists a folder (its _EXT_KIND; held equal by tests/test_t0171_things.py).
    readonly property var extKinds: ({
        "image": "png jpg jpeg gif webp bmp svg tif tiff ico heic avif jxl",
        "video": "mp4 mkv webm avi mov m4v wmv flv mpg mpeg ts",
        "audio": "mp3 flac ogg opus wav m4a aac wma aiff",
        "archive": "zip tar gz tgz bz2 tbz2 xz txz zst tzst 7z rar deb rpm iso",
        "pdf": "pdf",
        "code": "py js ts qml c h cpp hpp rs go java sh bash zsh fish rb php lua json yaml yml toml xml html css ini conf frag vert glsl sql",
        "text": "txt md rst log csv org tex",
        "doc": "odt ods odp doc docx xls xlsx ppt pptx rtf epub"
    })
    readonly property var extKind: {
        var m = {};
        for (var k in li.extKinds) {
            var e = String(li.extKinds[k]).split(" ");
            for (var i = 0; i < e.length; i++) m[e[i]] = k;
        }
        return m;
    }
    // A file known by its name (or path) alone, as the entry files-io.py would give for it.
    function fileEntry(name, isDir) {
        var s = String(name || ""), cut = s.lastIndexOf("/"), base = cut >= 0 ? s.substring(cut + 1) : s;
        var dot = base.lastIndexOf("."), x = dot > 0 ? base.substring(dot + 1).toLowerCase() : "";
        var k = li._own(li.extKind, x);
        return { "dir": isDir === true, "path": s, "kind": isDir === true ? "folder" : (k === undefined ? "file" : k), "type": x };
    }
    // Its picture ("" where the theme draws none for that kind, on another look: the caller keeps its own mark).
    function fileArt(name, isDir) { return li.entryArt(li.fileEntry(name, isDir)); }
    // The theme's name for a place, by the word the shell knows it by: a standard folder of the home folder, the
    // home folder itself, the bin, the network. Any other word is a plain folder.
    readonly property var placeWords: ({ "home": "user-home", "desktop": "user-desktop", "documents": "folder-documents",
        "downloads": "folder-downloads", "music": "folder-music", "pictures": "folder-pictures", "videos": "folder-videos",
        "projects": "folder-projects", "trash": "user-trash", "bin": "user-trash", "recent": "folder-recent", "starred": "folder-starred",
        "network": "network-workgroup", "server": "network-server", "cloud": "folder-cloud", "code": "folder-code",
        "vault": "folder-vault", "bookmarks": "user-bookmarks", "folder": "folder" })
    function placeName(word) {
        var n = li._own(li.placeWords, String(word || "").toLowerCase());
        return n === undefined ? "folder" : n;
    }
    // THE PART: LookIcons.Art { name: "folder-music"; size: 20 }, or { source: LookIcons.fileArt(name) }.
    // It shows the theme's own picture of a thing: an app or a device on its plate, a folder, a sheet. `bare` asks for
    // a device without its plate (thing(), the bar's and the tray's way), for marks too small to carry a plate.
    // `drawn` is false where there is no such picture (the name is not drawn, Magma, the file will not load) and for
    // a bare device with "White app icons" on: the caller then shows the line mark it always showed, so nothing is
    // ever an empty square. One static picture: no effect, no animation, nothing loaded for a name that is not drawn.
    component Art: Item {
        id: at
        property string name: ""
        property string source: ""
        property real size: 20
        property bool bare: false
        property bool lit: false
        readonly property string bareName: at.bare && at.source === "" ? LookIcons.thingName(at.name) : ""
        readonly property string url: at.source !== "" ? at.source : at.name === "" ? ""
            : at.bareName !== "" ? LookIcons.thing(at.bareName, at.lit) : at.bare && /\/scalable\/devices\//.test(LookIcons.own(at.name)) ? "" : LookIcons.own(at.name)
        readonly property bool drawn: at.url !== "" && atPic.status !== Image.Error
        readonly property rect spot: at.bareName !== "" ? Qt.rect(0, 0, at.size, at.size) : LookIcons.fit(at.url, at.size)
        width: size; height: size
        implicitWidth: size; implicitHeight: size
        Image {
            id: atPic
            visible: at.drawn
            x: at.spot.x; y: at.spot.y; width: at.spot.width; height: at.spot.height
            source: at.url
            sourceSize: Qt.size(Math.round(at.spot.width * Theme.dpr), Math.round(at.spot.height * Theme.dpr))
            asynchronous: false
            smooth: true
        }
    }
}
