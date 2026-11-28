pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Desktop widgets.
//
// WIP-140 owed this page. Prefs already reads widgets_enabled + widget_<slug>.
// The six chips live in Widgets.qml. Turning one off does NOT touch the bar
// clock, the calendar inside the clock popup, the Calendar app, or lock
// weather — those are separate. Owner 08-16 kept all six in the build
// (WIP-699); this page is how you hide the ones you do not use.
import Quickshell
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Desktop widgets")
    blurb: qsTr("Small widgets on the wallpaper. None of them is the bar clock.")

    readonly property bool master: SettingsStore.boolValue("widgets_enabled", true)

    // ── WIDGET STYLE (2026-11-20 · widget-themes-20261120.html) ──────────
    // Six faces for the same five widgets. The chooser writes `widget_style`;
    // each per-widget row writes `widget_style_<slug>` ("" = follow the
    // style); Ambient motion writes `widget_motion`. Prefs reads all three
    // and Widgets.qml swaps the face live. Thumbnails are static PNGs in
    // thumbs/, rendered once from the real widgets, so this page costs
    // nothing at runtime.
    readonly property var styleKeys: ["classic", "instrument", "reactor", "deck", "cryo", "orrery", "monolith"]
    readonly property var styleNames: ({
        "instrument": qsTr("Instrument"), "classic": qsTr("Classic"), "reactor": qsTr("Reactor Core"), "deck": qsTr("Engineering Deck"),
        "cryo": qsTr("Cryo Bank"), "orrery": qsTr("Orrery"), "monolith": qsTr("Monolith")
    })
    readonly property string styleNow: SettingsStore.stringValue("widget_style", "classic")
    readonly property var overrideOptions: {
        var o = [{ value: "", label: qsTr("Follow style") }];
        for (var i = 0; i < page.styleKeys.length; i++)
            o.push({ value: page.styleKeys[i], label: page.styleNames[page.styleKeys[i]] });
        return o;
    }

    component StyleTile: Item {
        id: tile
        required property string styleKey
        readonly property bool on: page.styleNow === tile.styleKey
        Layout.fillWidth: true
        implicitWidth: 120
        implicitHeight: thumbBox.height + nameRow.implicitHeight + 3 * Theme.s3
        activeFocusOnTab: true
        Accessible.role: Accessible.RadioButton
        Accessible.name: page.styleNames[tile.styleKey]
        Accessible.checked: tile.on
        Keys.onSpacePressed: SettingsStore.setValue("widget_style", tile.styleKey)
        Keys.onReturnPressed: SettingsStore.setValue("widget_style", tile.styleKey)

        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: tile.on ? Theme.soften(Theme.tokenAccentGround, Theme.aBorder) : Theme.soften(Theme.void_, Theme.gWell)
            border.width: tile.on || tile.activeFocus ? 2 : 1
            border.color: tile.on || tile.activeFocus ? Theme.tokenAccentInteractive
                          : Theme.soften(Theme.lookSeam, tileHov.hovered ? 0.85 : 0.5)
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
        Rectangle {
            id: thumbBox
            x: Theme.s3; y: Theme.s3
            width: parent.width - 2 * Theme.s3
            height: Math.round(width * 1.25)
            radius: Theme.r1 - 4
            color: Theme.void_
            clip: true
            Image {
                id: thumbImg
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                verticalAlignment: Image.AlignTop
                smooth: true
                asynchronous: true
                source: Qt.resolvedUrl("thumbs/widget-style-" + tile.styleKey + "-"
                                       + (Theme.lookMagma ? "magma" : "ice") + ".png")
            }
            // A style with no picture on disk says so instead of showing an
            // empty box (the Instrument face has none; see fix-settings report).
            Text {
                renderType: Theme.textCrisp
                anchors.centerIn: parent
                visible: thumbImg.status === Image.Error
                text: qsTr("No preview")
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
            }
        }
        RowLayout {
            id: nameRow
            x: Theme.s3
            y: thumbBox.y + thumbBox.height + Theme.s3
            width: parent.width - 2 * Theme.s3
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: page.styleNames[tile.styleKey]
                color: tile.on ? Theme.text : Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: tile.on ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                visible: tile.styleKey === "classic"
                text: qsTr("today")
                color: Theme.textDim
                font.family: Theme.fNum
                font.pixelSize: Theme.tMicro
            }
        }
        HoverHandler { id: tileHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: SettingsStore.setValue("widget_style", tile.styleKey) }
    }

    SetInstGeneric {
        label: qsTr("Desktop")
        status: page.master ? qsTr("On") : qsTr("Off")
        level: page.master ? 0 : -1
        live: page.styleNames[page.styleNow] || page.styleNow
        readouts: [
            { label: qsTr("Style"), value: page.styleNames[page.styleNow] || page.styleNow },
            { label: qsTr("Chips"), value: String(["widget_clock", "widget_vitals", "widget_sticky", "widget_calendar", "widget_weather", "widget_nowplaying"].filter(function (k) { return SettingsStore.boolValue(k, k !== "widget_nowplaying"); }).length), unit: "/ 6" },
            { label: qsTr("Motion"), value: SettingsStore.boolValue("widget_motion", true) && !Prefs.reducedMotion ? qsTr("Live") : qsTr("Still") }
        ]
    }

    SetCard {
        heading: qsTr("Desktop widgets")
        tone: page.tone
        note: qsTr("Turning this off hides every widget below. Drag a widget to move it. It snaps to a grid and stays clear of the bar and the icons. The taskbar clock, calendar popup, Calendar app and lock-screen weather are unaffected.")

        SetRow {
            title: qsTr("Desktop widgets")
            sub: page.master
                 ? qsTr("Widgets can show on the wallpaper")
                 : qsTr("All six are hidden · the taskbar clock stays")
            SetSwitch { key: "widgets_enabled"; defaultValue: true; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("Style")
        tone: page.tone
        note: qsTr("One look for all five widgets. Classic is the original look; the other five are full themes for the clock, system vitals, calendar, weather, note and Now Playing. Themed cards are a little wider, so the left column sits slightly further left. Every style shows the same information.")

        GridLayout {
            Layout.fillWidth: true
            Layout.margins: Theme.s6
            columns: width >= 660 ? 6 : 3
            columnSpacing: Theme.s4
            rowSpacing: Theme.s4
            Accessible.role: Accessible.Grouping
            Accessible.name: qsTr("Widget style")
            Repeater {
                model: page.styleKeys
                StyleTile {
                    required property string modelData
                    styleKey: modelData
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Per-widget style")
        tone: page.tone
        note: qsTr("Give one widget a different style. Follow style keeps it with the choice above.")

        SetRow {
            title: qsTr("Clock")
            SetChoice { key: "widget_style_clock"; defaultValue: ""; options: page.overrideOptions; tone: page.tone }
        }
        SetRow {
            title: qsTr("System vitals")
            SetChoice { key: "widget_style_vitals"; defaultValue: ""; options: page.overrideOptions; tone: page.tone }
        }
        SetRow {
            title: qsTr("Calendar")
            SetChoice { key: "widget_style_calendar"; defaultValue: ""; options: page.overrideOptions; tone: page.tone }
        }
        SetRow {
            title: qsTr("Weather")
            SetChoice { key: "widget_style_weather"; defaultValue: ""; options: page.overrideOptions; tone: page.tone }
        }
        SetRow {
            title: qsTr("Note")
            SetChoice { key: "widget_style_sticky"; defaultValue: ""; options: page.overrideOptions; tone: page.tone }
        }
        SetRow {
            title: qsTr("All follow style")
            sub: qsTr("Clear the five choices above")
            SetButton {
                text: qsTr("Reset")
                onClicked: SettingsStore.clearValues(["widget_style_clock", "widget_style_vitals",
                    "widget_style_calendar", "widget_style_weather", "widget_style_sticky"])
            }
        }
    }

    SetCard {
        heading: qsTr("Motion and colour")
        tone: page.tone
        note: qsTr("Ambient motion is the spinning rings, fluid and orbits. It pauses while a widget is hidden, the screen is locked, a fullscreen window covers the desktop or Reduce motion is on. When off, a widget only changes when its information does.")

        SetRow {
            title: qsTr("Ambient motion")
            sub: qsTr("Spinning rings, fluid, orbits")
            available: !Prefs.reducedMotion
            unavailableReason: qsTr("Turn off Reduce motion in Accessibility first")
            SetSwitch { key: "widget_motion"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            title: qsTr("Colours")
            sub: qsTr("Follows the look chosen in Appearance")
            valueText: Theme.lookMagma ? qsTr("Magma") : qsTr("Glacier")
        }
    }

    SetCard {
        heading: qsTr("Which chips")
        tone: page.tone
        note: qsTr("The first five are on to start with. Now Playing is off to start with and hides itself when nothing is playing.")

        SetRow {
            title: qsTr("Clock")
            sub: qsTr("A big clock on the wallpaper · not the taskbar clock")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_clock"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            title: qsTr("Vitals")
            sub: qsTr("Battery and volume · the flyout still has them")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_vitals"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            title: qsTr("Sticky note")
            sub: qsTr("A short list on the wallpaper")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_sticky"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            title: qsTr("Calendar")
            sub: qsTr("A glimpse of the month · not the Calendar app")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_calendar"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            title: qsTr("Weather")
            sub: qsTr("Now, the next 24 hours, ten days and official alerts")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_weather"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            title: qsTr("Now Playing")
            sub: qsTr("Play, pause and skip for the current track")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_nowplaying"; defaultValue: false; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("Calendar, weather and note")
        tone: page.tone
        note: qsTr("What the classic calendar, weather and note widgets show. The weather place is the one set in the Weather app.")

        SetRow {
            title: qsTr("Days of note")
            sub: qsTr("Holidays, clock changes and seasons · also in the clock popup and side panel")
            SetChoice {
                key: "calendar_days_of_note"
                defaultValue: "all"
                options: [{ value: "all", label: qsTr("All") },
                          { value: "holidays", label: qsTr("Holidays") },
                          { value: "none", label: qsTr("Off") }]
                tone: page.tone
            }
        }
        SetRow {
            title: qsTr("Weather: ten days first")
            sub: qsTr("Open the weather widget on the ten-day list instead of today's hours")
            SetSwitch { key: "widget_weather_week"; defaultValue: false; tone: page.tone }
        }
        SetRow {
            title: qsTr("Weather alerts")
            sub: qsTr("Official US warnings, watches and advisories for your place")
            SetSwitch { key: "widget_weather_alerts"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            title: qsTr("Finished notes")
            sub: qsTr("Keep ticked items on the note until you clear them")
            SetSwitch { key: "widget_note_show_done"; defaultValue: true; tone: page.tone }
        }
    }

    SetResetRow {
        what: qsTr("Desktop widgets")
        keys: ["widgets_enabled", "widget_clock", "widget_vitals", "widget_sticky",
               "widget_calendar", "widget_weather", "widget_nowplaying",
               "widget_style", "widget_style_clock", "widget_style_vitals",
               "widget_style_calendar", "widget_style_weather", "widget_style_sticky",
               "widget_motion", "calendar_days_of_note", "widget_weather_week",
               "widget_weather_alerts", "widget_note_show_done"]
    }
}
