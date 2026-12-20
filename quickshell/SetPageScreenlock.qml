pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & security ▸ Lock screen.   MODULE 2.
//
// The three keys already existed on Notifications (`WIP-415`, `WIP-419`).
// No new keys and no new defaults: `13uv` checks each key has both a switch
// and a reader. This page is the catalog stub filled in — same store, same
// readers (Toasts / LockMedia), kit controls only.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    title: qsTr("Lock screen")
    blurb: qsTr("Lock this session, then choose what is visible while it is locked.")

    readonly property bool showNotif: SettingsStore.boolValue("lock_notifications", true)
    readonly property bool hideBody: SettingsStore.boolValue("lock_notifications_hide_body", false)
    readonly property bool mediaCtl: SettingsStore.boolValue("lock_media_control", false)

    // ── THE EARTH (owner ask, 2026-08-23) ────────────────────────────────
    // ⚠ TRUE (owner 08-27). Stay in step with Prefs.qml's `lock_earth_on`.
    // These two defaults disagreed for one commit: Prefs went to false after
    // the 2026-08-23 lock failure and this page was left saying true. The
    // result is the worst kind of settings bug — the page showed the Earth as
    // ON, the lock had it OFF, and the owner went and looked at his lock screen
    // twice before reporting that the switch was lying to him. A default is
    // duplicated here because SettingsStore reads the file directly; when one
    // moves, the other moves.
    readonly property bool   earthOn:     SettingsStore.boolValue("lock_earth_on", true)
    // ── SNAPPED TO AN OFFERED SIZE ───────────────────────────────────────
    // The three choices are 0.55 / 0.72 / 0.90, and settings.json can easily
    // hold something that is none of them — the owner's still says 1.30, left
    // over from when that was on the menu. A SetChoice whose value matches no
    // option renders with NOTHING selected, so the page would show a size
    // chooser with no size chosen while the lock quietly used a fourth number.
    // Snapping to the nearest offered value means the page always tells the
    // truth about what is in force.
    readonly property real earthSizeRaw:
        Math.min(0.95, SettingsStore.numberValue("lock_earth_size", 0.72))
    readonly property real earthSize: {
        const opts = [0.55, 0.72, 0.90];
        let best = opts[0];
        for (let i = 1; i < opts.length; i++)
            if (Math.abs(opts[i] - page.earthSizeRaw) < Math.abs(best - page.earthSizeRaw))
                best = opts[i];
        return best;
    }
    readonly property string earthSide:   SettingsStore.stringValue("lock_earth_side", "left")
    readonly property bool   earthBolts:  SettingsStore.boolValue("lock_earth_bolts", true)

    readonly property real earthCentreX: page.earthSide === "centre" ? 0.50
                                       : page.earthSide === "right"  ? 0.70 : 0.30

    readonly property bool moonOn: SettingsStore.boolValue("lock_moon_on", false)
    // ⚠ THE FALLBACK IS THEME-DEPENDENT, and this page has to compute it the
    // SAME WAY Prefs.lockScene does. Since 2026-09-06 an ABSENT `lock_scene`
    // means "the scene this theme opens with" — the orbit view on NYXUS (the
    // one the owner kept; earthrise is a pick, never a default), the Ocular on
    // alien. A page that kept a flat default would
    // show "In orbit" selected on a fresh alien install while the lock screen
    // actually drew the Ocular: the page and the shell are two readers of one
    // file, and this is precisely the disagreement the rule at the top of
    // SetPageAppearance.qml exists to prevent.
    //
    // Keep this expression and Prefs.lockScene's in step. Both must also stay
    // in step with the options list below — a value the enum accepts but the
    // list does not show is a setting the owner can land on and cannot leave.
    // ⚠ Neither sentence is the enforcement: `tests/test_t0049_d3_static.py`
    // compares the options against the reader's accepted set, and this
    // expression's answers against Prefs.lockScene's. A comment cannot check
    // itself (TRK-3744). (F-D3-06: the file named here before was not in the tree.)
    readonly property string markTheme: SettingsStore.stringValue("mark_theme", "nyxus")
    readonly property string sceneFallback: page.markTheme === "alien" ? "ocular"
                                                                      : "sky"
    readonly property string scene: SettingsStore.stringValue("lock_scene",
                                                             page.sceneFallback)

    // The guard can say no on purpose (an account with no password would be
    // locked out) and then exits 0 with the reason on stderr, so the reason is
    // read from stderr as well as from the exit code. Nothing here is silent:
    // whatever the guard said shows in the "Lock now" row.
    property string lockNote: ""
    Process {
        id: lockNow
        running: false
        command: ["env", page.execPath, "nyxus-lock-guard"]   // TRK-3435
        stderr: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                var why = "";
                for (var i = 0; i < lines.length; ++i)
                    if (/refusing|cannot determine|no locker/i.test(lines[i])) {
                        why = lines[i].replace(/^nyxus-lock-guard:\s*/, "").trim();
                        break;
                    }
                if (why !== "")
                    page.lockNote = qsTr("Did not lock: %1").arg(why);
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.lockNote === "")
                page.lockNote = qsTr("Could not lock the screen: the lock helper failed (exit %1).").arg(code);
        }
    }

    readonly property string sceneLabel: page.scene === "earthrise" ? qsTr("On the Moon")
                                       : page.scene === "ocular" ? qsTr("The Ocular") : qsTr("In orbit")

    // ══ LOCK ═══════════════════════════════════════════════════════════
    // Redesign 2026-11-28: the summary row said "Lock screen" over the page's own blurb with a green
    // "Armed" chip (jargon, and a status this page does not measure). The first section is now the
    // action itself, Lock now, with what the lock shows in its caption. Sign-in & encryption and
    // Keep awake are links, not part of locking now: they moved to "Also on this machine" (audit M).
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "lock"
            title: page.sceneLabel
            status: qsTr("Super + L"); statusTone: "ok"
            sub: qsTr("What anyone at the keyboard sees until your password or your finger opens it")
            note: page.lockNote
            reads: [
                { label: qsTr("Notifications"), value: !page.showNotif ? qsTr("Hidden") : page.hideBody ? qsTr("Names only") : qsTr("In full"), words: true, hot: page.showNotif && !page.hideBody, hotText: qsTr("OPEN"), note: !page.showNotif ? qsTr("nothing shows") : page.hideBody ? qsTr("who, not what") : qsTr("anyone can read them") },
                { label: qsTr("Music"), value: page.mediaCtl ? qsTr("Keys work") : qsTr("Keys off"), words: true, note: page.mediaCtl ? qsTr("play and pause while locked") : qsTr("only what plays is shown") },
                { label: qsTr("Moon"), value: page.moonOn ? qsTr("Out") : qsTr("Hidden"), note: qsTr("in the scene") } ]
            SetButton { text: qsTr("Lock now"); icon: "lock"; busy: lockNow.running; onClicked: { page.lockNote = ""; lockNow.running = true; } }
            SetButton { text: qsTr("When it locks"); icon: "clock"; onClicked: Bus.openSettings("idle") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Lock")
            tone: page.tone
            note: qsTr("The same as the lock option in the menu and in Security. Super+L works too.")

            SetRow {
                icon: "lock"
                minH: 70
                title: qsTr("Lock now")
                sub: page.lockNote !== "" ? page.lockNote
                     : qsTr("%1 · notifications %2").arg(page.sceneLabel)
                           .arg(!page.showNotif ? qsTr("off") : page.hideBody ? qsTr("without their text") : qsTr("in full"))

                SetButton {
                    text: qsTr("Lock")
                    tone: page.tone
                    busy: lockNow.running
                    enabled: !lockNow.running
                    onClicked: { page.lockNote = ""; lockNow.running = true; }
                }
            }
        } }

    SetCard {
        heading: qsTr("The scene")
        tone: page.tone
        note: qsTr("Where you are standing. In orbit, the Earth hangs in the star field with the "
                 + "moon where it really is tonight. On the Moon, you are on the surface with the "
                 + "lunar ground below you and the Earth rising over it — still turning, still "
                 + "wearing its real weather. The Ocular is deep sky instead: no planet, a live "
                 + "star field under aurora, and the mark drawn in stars overhead. Switching "
                 + "away from a scene never changes its settings — your Earth comes back exactly "
                 + "as you left it.")

        SetRow {
            icon: "img"
            title: qsTr("Scene")
            sub: page.scene === "earthrise" ? qsTr("The Earth rising over the Moon")
                 : page.scene === "ocular" ? qsTr("Deep sky and the mark in stars")
                 : qsTr("The Earth among the stars")

            SetChoice {
                key: "lock_scene"
                // Not a literal: the default IS the theme's fallback, so that
                // "unset" highlights the scene the lock screen actually draws.
                defaultValue: page.sceneFallback
                value: page.scene
                // ⚠ These must stay in step with Prefs.lockScene's accepted
                // list. A value the enum takes but this list does not show is a
                // setting the owner can land on and cannot get back out of.
                options: [
                    { label: qsTr("In orbit"),    value: "sky" },
                    { label: qsTr("On the Moon"), value: "earthrise" },
                    { label: qsTr("The Ocular"),  value: "ocular" }
                ]
                tone: page.tone
                onChosen: function (v) { SettingsStore.setValue("lock_scene", v); }
            }
        }
    }

    SetCard {
        heading: qsTr("The Moon")
        tone: page.tone
        note: qsTr("Tonight's actual moon, in the place it actually is. The phase is not a drawn "
                 + "shape — a real sphere wearing NASA's lunar map is lit from where the sun "
                 + "really is, so the crescent falls across real craters. It sits low when the "
                 + "moon is low, and goes orange then too, because that is what the air does to "
                 + "it. Below the horizon it is not drawn, because it is not there.")

        SetRow {
            icon: "moon"
            title: qsTr("Moon")
            sub: qsTr("Show tonight's moon on the lock screen")
            available: page.scene === "sky"
            unavailableReason: qsTr("Only shown in orbit")

            SetSwitch {
                key: "lock_moon_on"
                defaultValue: false
                tone: page.tone
            }
        }

        SetRow {
            icon: "zoom"
            title: qsTr("Moon size")
            sub: qsTr("How large tonight's moon looks")
            available: page.moonOn && page.scene === "sky"
            unavailableReason: page.scene !== "sky"
                               ? qsTr("Only shown in orbit")
                               : qsTr("Turn on the Moon first")
            SetSlider {
                key: "lock_moon_scale"
                width: 250
                tone: page.tone
                from: 0.5; to: 2.0; snap: 0.1; defaultValue: 1.0
                format: function (v) { return Math.round(v * 100) + "%"; }
            }
        }
    }

    SetCard {
        heading: qsTr("The Earth")
        tone: page.tone
        note: qsTr("A real Earth in the lock screen's starfield, turned to where you are and lit "
                 + "by the actual sun. The clouds are live satellite weather, so the sky on the "
                 + "planet is the sky outside. The wallpaper underneath is untouched — this is a "
                 + "layer over it, and turning it off gives back exactly the lock you had.")

        // ── the preview ──────────────────────────────────────────────────
        // The owner's ask, in his words: "i want people to be able to choose
        // from and view it before to see if thats what they want". So this is
        // the real thing, not a picture of it — the same LockEarth component
        // and the same shader the lock draws, reading the same settings, at
        // 16:9 so the proportions are honest.
        //
        // Redesign 2026-11-28 (audit screenlock H, P14): it was a 370 px box in the column, the
        // only thing on the page that was not a row. It is now the trailing item of a Preview row,
        // 160 x 90 (16:9), shown while the Earth is on (off, there is nothing to preview; the
        // Earth row says so).
        //
        // `live: false` here as everywhere else: it redraws on its own minute
        // timer, so an open Settings page costs nothing while you read it.
        SetRow {
            icon: "screen"
            title: qsTr("Preview")
            sub: qsTr("The lock screen with these settings")
            available: page.earthOn

            Item {
                width: 160
                height: 90
                clip: true

                Rectangle { anchors.fill: parent; color: Theme.void_; radius: Theme.r2 }
                Image {
                    anchors.fill: parent
                    source: Qt.resolvedUrl("lock-still.png")
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
                LockEarth {
                    anchors.fill: parent
                    sizeFrac: page.earthSize
                    centreX: page.earthCentreX
                    lightning: page.earthBolts
                    live: false
                }
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    radius: Theme.r2
                    border.width: Theme.mxBleed ? 0 : Theme.hair
                    border.color: Theme.soften(Theme.seamInk, Theme.aStrong)
                }
            }
        }

        SetRow {
            icon: "globe"
            title: qsTr("Earth")
            sub: page.earthOn ? qsTr("On · the Earth hangs in the lock's starfield")
                              : qsTr("Off · the lock keeps its starfield")

            SetSwitch {
                key: "lock_earth_on"
                defaultValue: true
                tone: page.tone
            }
        }

        // All three sizes kept, by owner ruling — he was shown these and kept
        // the set rather than picking one and discarding the others.
        SetRow {
            icon: "zoom"
            title: qsTr("Earth size")
            sub: qsTr("How large the globe is")
            available: page.earthOn
            unavailableReason: qsTr("Turn on the Earth to choose a size")

            SetChoice {
                key: "lock_earth_size"
                defaultValue: 0.72
                value: page.earthSize
                // ⚠ The largest is 0.90, not the 1.30 this shipped with. At 1.30
                // the globe is 1404 px across on a 1080 px screen, so it was cut
                // off top and bottom -- the owner: "it gets cut out of the
                // background its so big". 0.90 is the largest that still shows the
                // whole planet on a 16:9 panel with a margin.
                options: [
                    { label: qsTr("Small"),  value: 0.55 },
                    { label: qsTr("Medium"), value: 0.72 },
                    { label: qsTr("Large"),  value: 0.90 }
                ]
                tone: page.tone
                onChosen: function (v) { SettingsStore.setValue("lock_earth_size", v); }
            }
        }

        SetRow {
            icon: "swap"
            title: qsTr("Earth position")
            sub: qsTr("Where it sits on the screen")
            available: page.earthOn
            unavailableReason: qsTr("Turn on the Earth to set its position")

            SetChoice {
                key: "lock_earth_side"
                defaultValue: "left"
                value: page.earthSide
                options: [
                    { label: qsTr("Left"),   value: "left" },
                    { label: qsTr("Centre"), value: "centre" },
                    { label: qsTr("Right"),  value: "right" }
                ]
                tone: page.tone
                onChosen: function (v) { SettingsStore.setValue("lock_earth_side", v); }
            }
        }

        SetRow {
            icon: "storm"
            title: qsTr("Storms")
            sub: qsTr("Let thunderstorms flash on the night side")
            available: page.earthOn
            unavailableReason: qsTr("Turn on the Earth to show this")

            SetSwitch {
                key: "lock_earth_bolts"
                defaultValue: true
                tone: page.tone
            }
        }
    }

    SetCard {
        heading: qsTr("While locked")
        tone: page.tone
        note: qsTr("The same notifications as the desktop. Hiding contents still shows that "
                   + "something arrived and which app it came from. Media "
                   + "controls are off by default, because anyone at a locked computer could then "
                   + "pause or skip without the password.")

        SetRow {
            icon: "bell"
            title: qsTr("Notifications")
            sub: qsTr("Show notifications while locked")

            SetSwitch {
                key: "lock_notifications"
                defaultValue: true
                tone: page.tone
            }
        }

        // the caption says what the switch does NOW (it described only the On state, under an
        // Off switch: audit L)
        SetRow {
            icon: "eye-off"
            title: qsTr("Hide contents")
            sub: page.hideBody ? qsTr("On · the app shows, the message does not")
                               : qsTr("Off · the whole message shows")
            available: page.showNotif
            unavailableReason: qsTr("Turn on Notifications first")

            SetSwitch {
                key: "lock_notifications_hide_body"
                defaultValue: false
                tone: page.tone
            }
        }

        SetRow {
            icon: "media"
            title: qsTr("Media controls")
            sub: qsTr("Play, pause and skip from the lock screen")

            SetSwitch {
                key: "lock_media_control"
                defaultValue: false
                tone: page.tone
            }
        }
    }

    // the one cross-link block, named as on every page (these two sat in "Lock now")
    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone

        SetRow {
            icon: "key"
            title: qsTr("Sign-in & encryption")
            sub: qsTr("Fingerprint, disk encryption, firmware and firewall")
            navigates: true
            onActivated: Bus.openSettings("security")
        }

        SetRow {
            icon: "eye"
            title: qsTr("Keep awake")
            sub: qsTr("Screensaver and idle lock timers")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }
    }

    SetResetRow {
        what: qsTr("Lock screen")
        keys: ["lock_scene", "lock_moon_on", "lock_moon_scale", "lock_earth_on",
               "lock_earth_size", "lock_earth_side", "lock_earth_bolts",
               "lock_notifications", "lock_notifications_hide_body", "lock_media_control"]
    }
}
