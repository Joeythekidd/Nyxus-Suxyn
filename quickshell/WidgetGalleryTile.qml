pragma ComponentBehavior: Bound
// Nyxus Suxyn — one tile of the widget gallery (Settings > Desktop widgets, 2026-12-02): a small drawn
// preview of the widget, its name and what it does, its size (Small / Medium / Large, the same
// `widget_size_<slug>` key the widget's right-click menu writes) and Add / Remove (the same
// `widget_<slug>` switch the rest of the page has always used). The preview is a still sketch in the
// look's own tokens; it reads no data and starts nothing.
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

Item {
    id: tile

    property string slug: ""
    property string title: ""
    property string sub: ""
    property bool defaultOn: true
    property bool master: true
    property real tone: 0.35

    readonly property bool on: SettingsStore.boolValue("widget_" + tile.slug, tile.defaultOn)

    implicitHeight: body.implicitHeight + 2 * Theme.s5
    implicitWidth: 300

    // the card
    // 12-11 BLACK FROM THE GLASS: a gallery tile is a tile pool; the one on the desktop is the deepest pool
    // one-surface-1212: with one surface per panel the tile draws no card at all, on the desktop or not; "On desktop" is said by its chip
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: tile.on && !Theme.oneSurface ? "deep" : "tile"; radius: Theme.r2 }
    Rectangle {
        visible: !Theme.mxBleed
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.swText, tile.on ? 0.06 : 0.035)
        border.width: Theme.hair
        border.color: tile.on ? Theme.soften((Theme.mxBleed ? Theme.mbW : Theme.weave), 0.55) : Theme.soften(Theme.washInk, 0.12)
        antialiasing: true
    }

    ColumnLayout {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s5 }
        spacing: Theme.s4

        // ── the preview ──
        RoseFace {
            plain: true; asWell: true
            id: pv
            Layout.fillWidth: true
            Layout.preferredHeight: 112
            radius: Theme.r1
            color: Theme.soften(Theme.void_, 0.55)
            border.width: Theme.hair
            border.color: Theme.soften(Theme.seamInk, 0.35)
            clip: true
            opacity: tile.on ? 1 : 0.62
            antialiasing: true
            Loader {
                anchors.fill: parent
                anchors.margins: Theme.s4
                sourceComponent: tile.slug === "clock" ? pvClock
                               : tile.slug === "vitals" ? pvVitals
                               : tile.slug === "sticky" ? pvSticky
                               : tile.slug === "calendar" ? pvCalendar
                               : tile.slug === "weather" ? pvWeather
                               : tile.slug === "nowplaying" ? pvPlaying
                               : tile.slug === "photos" ? pvPhotos : null
            }
            // the On chip
            Rectangle {
                visible: tile.on && !Theme.mxBleed
                anchors { right: parent.right; top: parent.top; margins: Theme.s3 }
                height: 18; width: onT.implicitWidth + 2 * Theme.s4; radius: 9
                color: Theme.soften((Theme.mxBleed ? Theme.mbW : Theme.weave), 0.28)
                Text { id: onT; anchors.centerIn: parent; text: qsTr("ON DESKTOP"); font.pixelSize: Theme.tMicro; font.letterSpacing: 1.2
                       font.family: Theme.fUi; color: (Theme.mxBleed ? Theme.mbW : Theme.weaveGlow); renderType: Theme.textCrisp }
            }
            // black from the glass (settings-hub-1211): the same chip as everywhere in Settings, a black pool and a white point
            Loader { active: tile.on && Theme.mxBleed; visible: active; anchors { right: parent.right; top: parent.top; margins: Theme.s3 }
                sourceComponent: SetChip { text: qsTr("On desktop"); tone: "ok" } }
        }

        // ── name and what it does ──
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: tile.title; color: Theme.swText; font.pixelSize: Theme.tHead
                   font.family: Theme.fUiTitle; font.weight: Font.Medium; elide: Text.ElideRight; renderType: Theme.textCrisp }
            Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: tile.sub; color: Theme.textSoft; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                   wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; renderType: Theme.textCrisp
                   Layout.preferredHeight: Math.ceil(Theme.tCaption * 1.4) * 2; verticalAlignment: Text.AlignTop }
        }

        // ── size + add / remove ──
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            SetChoice {
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                small: true                      // T-0218: three sizes and the button keep inside the tile
                key: "widget_size_" + tile.slug
                defaultValue: "m"
                options: [{ value: "s", label: qsTr("Small") }, { value: "m", label: qsTr("Medium") }, { value: "l", label: qsTr("Large") }]
                tone: tile.tone
            }
            SetButton {
                text: tile.on ? qsTr("Remove") : qsTr("Add")
                icon: tile.on ? "minus" : "plus"
                enabled: tile.master
                onClicked: SettingsStore.setValue("widget_" + tile.slug, !tile.on)
            }
        }
    }

    // ══ the sketches ══
    component Dim: Text { color: Theme.swLabel; font.pixelSize: Theme.tMicro; font.family: Theme.fUi; font.letterSpacing: 1.2; renderType: Theme.textCrisp }

    Component {
        id: pvClock
        Item {
            id: pvc
            // clock-dial-1211: the round watch when that is the Clock's face (the key the card itself reads); it stands at 10:10
            readonly property bool analog: Theme.analogClock && SettingsStore.stringValue("widget_clock_face", "analog") !== "digital"
            Dim { text: qsTr("CLOCK") }
            Loader {
                active: pvc.analog
                anchors.centerIn: parent; width: Math.min(parent.width, parent.height); height: width
                sourceComponent: Component { WatchDial { running: false; freezeMs: new Date(2026, 11, 2, 10, 10, 30).getTime() } }
            }
            Text { visible: !pvc.analog; anchors.centerIn: parent; anchors.verticalCenterOffset: -6; text: "10:42"; color: Theme.swText; font.pixelSize: 40
                   font.weight: Font.Light; font.family: Theme.fUiTitle; renderType: Theme.textCrisp }
            Text { visible: !pvc.analog; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
                   text: qsTr("TUESDAY 2 DECEMBER"); color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.letterSpacing: 1.4; renderType: Theme.textCrisp }
            Rectangle { visible: !pvc.analog; anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 3; radius: 1.5; color: Theme.soften(Theme.washInk, 0.10)
                Rectangle { width: parent.width * 0.44; height: parent.height; radius: 1.5; color: (Theme.mxBleed ? Theme.mbW : Theme.weave) } }
        }
    }
    Component {
        id: pvVitals
        Item {
            Dim { text: qsTr("VITALS") }
            Row {
                anchors.centerIn: parent; anchors.verticalCenterOffset: 6; spacing: Theme.s7
                SetRing { size: 64; frac: 0.38; value: "38"; unit: "CPU" }
                SetRing { size: 64; frac: 0.61; value: "61"; unit: "GPU"; hot: false }
            }
        }
    }
    Component {
        id: pvSticky
        Item {
            Dim { text: qsTr("STICKY") }
            Column {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: 8 }
                spacing: 9
                Repeater {
                    model: [{ t: qsTr("Call the plumber"), d: true }, { t: qsTr("Buy milk"), d: false }, { t: qsTr("Back up photos"), d: false }]
                    delegate: Row {
                        required property var modelData
                        spacing: Theme.s4
                        Rectangle { width: 11; height: 11; radius: 3; color: modelData.d ? (Theme.mxBleed ? Theme.mbW : Theme.weave) : "transparent"
                            border.width: Theme.hair; border.color: modelData.d ? (Theme.mxBleed ? Theme.mbW : Theme.weave) : Theme.textLabel }
                        Text { text: modelData.t; color: modelData.d ? Theme.textLabel : Theme.textValue; font.family: Theme.fUi; font.pixelSize: 11
                               font.strikeout: modelData.d; renderType: Theme.textCrisp }
                    }
                }
            }
        }
    }
    Component {
        id: pvCalendar
        Item {
            Dim { text: qsTr("DECEMBER") }
            Grid {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                columns: 7; spacing: 6
                Repeater {
                    model: 21
                    delegate: Rectangle {
                        required property int index
                        width: 14; height: 14; radius: 7
                        color: index === 8 ? (Theme.mxBleed ? Theme.mbW : Theme.weave) : "transparent"
                        border.width: index === 8 ? 0 : Theme.hair; border.color: Theme.soften(Theme.washInk, 0.14)
                        Rectangle { visible: index === 3 || index === 12 || index === 16; width: 3; height: 3; radius: 1.5
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 1 } color: (Theme.mxBleed ? Theme.mbW : Theme.teal) }
                    }
                }
            }
        }
    }
    Component {
        id: pvWeather
        Item {
            Dim { text: qsTr("WEATHER") }
            Row {
                anchors.centerIn: parent; anchors.verticalCenterOffset: 4; spacing: Theme.s5
                Text { text: "21°"; color: Theme.swText; font.pixelSize: 38; font.weight: Font.Light; font.family: Theme.fUiTitle; renderType: Theme.textCrisp }
                // T-0171: the weather widget's sample sky is the theme's sun in colour
                Item { anchors.verticalCenter: parent.verticalCenter; width: 30; height: 30
                    LookIcons.Sign { id: wgSun; visible: wgSun.drawn; anchors.centerIn: parent; name: "weather-clear"; box: 30; ink: (Theme.mxBleed ? Theme.mbW : Theme.goldGlow) }
                    NyxIcon { visible: !wgSun.drawn; anchors.centerIn: parent; name: "sun"; size: 30; color: (Theme.mxBleed ? Theme.mbW : Theme.goldGlow) } }
            }
            Text { anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 2 }
                   text: qsTr("Clear  ·  feels 19°  ·  H 24 L 12"); color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
        }
    }
    Component {
        id: pvPlaying
        Item {
            Dim { text: qsTr("NOW PLAYING") }
            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter; verticalCenterOffset: 8 }
                spacing: Theme.s5
                Rectangle { width: 54; height: 54; radius: 6; gradient: Gradient {
                    GradientStop { position: 0; color: Theme.soften((Theme.mxBleed ? Theme.mbW : Theme.weave), 0.75) }
                    GradientStop { position: 1; color: Theme.soften(Theme.seamInk, 0.55) } } }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 5
                    Text { text: qsTr("Midnight Drive"); color: Theme.swText; font.family: Theme.fUi; font.pixelSize: 12; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                    Text { text: qsTr("Neon Harbor"); color: Theme.textSoft; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                    Row { spacing: Theme.s5
                        NyxIcon { name: "prev"; size: 12; color: Theme.swBody }
                        NyxIcon { name: "play"; size: 12; color: Theme.rose ? (Theme.mxBleed ? Theme.mbW : Theme.weaveGlow) : (Theme.mxBleed ? Theme.mbW : Theme.lookHot) }
                        NyxIcon { name: "next"; size: 12; color: Theme.textSoft } }
                }
            }
        }
    }
    Component {
        id: pvPhotos
        Item {
            Dim { text: qsTr("PHOTOS") }
            // a drawn picture in its frame: the moon over two hills
            Rectangle {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                width: 116; height: 74; radius: 6; antialiasing: true; color: Theme.soften(Theme.washInk, 0.06)
                border.width: Theme.hair; border.color: Theme.soften(Theme.washInk, 0.22)
                Shape {
                    anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                    ShapePath { strokeColor: Theme.mxBleed ? Theme.mbT2 : Theme.swBody; strokeWidth: 1.4; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
                        PathPolyline { path: [Qt.point(12, 58), Qt.point(40, 28), Qt.point(58, 46), Qt.point(72, 34), Qt.point(104, 58)] } }
                    ShapePath { strokeColor: "transparent"; fillColor: Theme.mxBleed ? Theme.mbW : Theme.weaveGlow
                        PathAngleArc { centerX: 80; centerY: 20; radiusX: 5; radiusY: 5; startAngle: 0; sweepAngle: 360 } }
                }
            }
        }
    }
}
