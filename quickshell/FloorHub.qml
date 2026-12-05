pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// THE FLOOR — stars, then three words. Pick one, that page replaces the hub.
Item {
    id: hub

    property string page: "home"
    property int door: 0
    focus: true

    readonly property bool atHome: hub.page === "home"
    // TRK-4216 — the doors carry a second line now. `ink` is unchanged and
    // deliberate: Theme.qml:135 rules that the Floor hub "wears BOTH layers
    // at once (ice/plum + magma). Never remapped." That ruling holds here.
    property bool cabinetOk: false
    readonly property var allWorlds: [
        { id: "games",  title: qsTr("Games"),  sub: qsTr("CONSOLES & ARCADE"), ink: Theme.magmaGold },
        { id: "movies", title: qsTr("Movies"), sub: qsTr("80s & 90s SHOWS"),   ink: Theme.icePlumGlow },
        { id: "music",  title: qsTr("Music"),  sub: qsTr("YOUR LIBRARY"),      ink: Theme.iceCyan }
    ]
    // Movies only exists when ~/ToonCabinet/index.html does.
    readonly property var worlds: hub.allWorlds.filter(function (w) {
        return w.id !== "movies" || hub.cabinetOk
    })
    onWorldsChanged: {
        if (hub.door > hub.worlds.length - 1)
            hub.door = Math.max(0, hub.worlds.length - 1)
        if (hub.page === "movies" && !hub.cabinetOk)
            hub.goHome()
    }
    function worldIndex(id) {
        for (var i = 0; i < hub.worlds.length; i++)
            if (hub.worlds[i].id === id)
                return i
        return -1
    }
    Process {
        id: cabinetCheck
        running: false
        command: ["test", "-f", (SettingsStore.stringValue("floor_cabinet_dir", "") || ((Quickshell.env("HOME") || "") + "/ToonCabinet")) + "/index.html"]
        onExited: function (code) { hub.cabinetOk = (code === 0) }
    }
    Component.onCompleted: cabinetCheck.running = true
    onAtHomeChanged: if (hub.atHome) { cabinetCheck.running = false; cabinetCheck.running = true }

    function goHome() {
        hub.page = "home"
        hub.forceActiveFocus()
    }

    function enter(name) {
        hub.page = name
    }

    function enterDoor() {
        var w = hub.worlds[hub.door]
        if (w)
            hub.enter(w.id)
    }

    function pickDoor(i) {
        hub.door = Math.max(0, Math.min(hub.worlds.length - 1, i))
    }

    Keys.onPressed: function (e) {
        var k = e.key
        if (k === Qt.Key_H) {
            hub.goHome()
            e.accepted = true
            return
        }
        if (k === Qt.Key_G) {
            if (hub.worldIndex("games") < 0) { e.accepted = true; return }
            hub.pickDoor(hub.worldIndex("games"))
            hub.enter("games")
            e.accepted = true
            return
        }
        if (k === Qt.Key_M || k === Qt.Key_V) {
            if (hub.worldIndex("movies") < 0) { e.accepted = true; return }
            hub.pickDoor(hub.worldIndex("movies"))
            hub.enter("movies")
            e.accepted = true
            return
        }
        if (k === Qt.Key_U) {
            hub.pickDoor(hub.worldIndex("music"))
            hub.enter("music")
            e.accepted = true
            return
        }
        if (k === Qt.Key_Escape || k === Qt.Key_Backspace) {
            hub.goHome()
            e.accepted = true
            return
        }
        if (hub.atHome) {
            if (k === Qt.Key_Left) {
                hub.pickDoor(hub.door - 1)
                e.accepted = true
            } else if (k === Qt.Key_Right) {
                hub.pickDoor(hub.door + 1)
                e.accepted = true
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                hub.enterDoor()
                e.accepted = true
            }
            return
        }
        if (hub.page === "games") {
            if (k === Qt.Key_Left) gamesView.move(0, -1)
            else if (k === Qt.Key_Right) gamesView.move(0, 1)
            else if (k === Qt.Key_Up) gamesView.move(-1, 0)
            else if (k === Qt.Key_Down) gamesView.move(1, 0)
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) gamesView.openCabinet()
            else return
            e.accepted = true
            return
        }
        if (hub.page === "movies") {
            if (k === Qt.Key_Left) moviesView.move(0, -1)
            else if (k === Qt.Key_Right) moviesView.move(0, 1)
            else if (k === Qt.Key_Up) moviesView.move(-1, 0)
            else if (k === Qt.Key_Down) moviesView.move(1, 0)
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) moviesView.openCabinet()
            else return
            e.accepted = true
            return
        }
        if (hub.page === "music") {
            if (k === Qt.Key_Left) musicView.move(-1)
            else if (k === Qt.Key_Right) musicView.move(1)
            else if (k === Qt.Key_Up) musicView.tabStep(-1)
            else if (k === Qt.Key_Down) musicView.tabStep(1)
            else if (k === Qt.Key_Space) MediaSource.togglePlaying()
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) musicView.activate()
            else return
            e.accepted = true
        }
    }

    Item {
        id: homeLayer
        visible: hub.atHome
        enabled: hub.atHome
        z: 0
        anchors.fill: parent

        // ══ TRK-4216 · the hub was three words in a row ════════════════
        // Owner, 2026-09-16: *"i want the hub to look amaing ... i want that
        // layout and eeverything flawless and cool as hell"*.
        //
        // What was here: a centred `Row` of three bare `Text` items at a
        // hardcoded 88 px, unselected ones dropped to 0.42 opacity, and
        // nothing else on the screen. Two things were wrong with it beyond
        // being plain. First, 88 px is a LAPTOP size: this window only ever
        // opens on a 10-foot screen (`Floor.qml` gates it on HDMI), and the
        // owner's is 3840x2160, so the words were 4% of the panel height and
        // read as a caption from the couch. Every size here is a fraction of
        // `hub.height`, so it scales with whatever television it lands on.
        // Second, the row was centred on the WHOLE panel, and the lava
        // planet occupies the left 46% of it — so "Games" was sitting on the
        // planet's right limb. The doors are right-aligned now and the
        // planet keeps its own half of the frame.
        //
        // The doors are real doors: a glass card on the stars, its own ink
        // on the rim, a second line saying what is behind it, and a wash of
        // that ink behind the open one. Nothing about the ink CHOICE moves —
        // Theme.qml:135 rules the Floor wears both layers and is never
        // remapped, so gold/plum/cyan stay exactly as they were.

        // The mark, so the screen has a top-left the way a lobby does.
        Column {
            x: Math.round(hub.width * 0.055)
            y: Math.round(hub.height * 0.075)
            spacing: Math.round(hub.height * 0.014)

            Text {
                renderType: Theme.textCrisp
                text: "NYXUS"
                color: Theme.text
                font.family: Theme.uiFont(Math.round(hub.height * 0.030))
                font.pixelSize: Math.round(hub.height * 0.030)
                font.weight: Theme.wTitle
                font.letterSpacing: 12
            }
            Rectangle {
                width: Math.round(hub.height * 0.085)
                height: 2
                radius: 1
                color: Theme.magmaGold
                opacity: 0.9
            }
            Text {
                renderType: Theme.textCrisp
                text: qsTr("THE FLOOR")
                color: Theme.textMuted
                font.family: Theme.uiFont(Math.round(hub.height * 0.0155))
                font.pixelSize: Math.round(hub.height * 0.0155)
                font.letterSpacing: 7
            }
        }

        Row {
            id: doorRow
            anchors.right: parent.right
            anchors.rightMargin: Math.round(hub.width * 0.05)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Math.round(hub.width * 0.018)

            Repeater {
                model: hub.worlds

                Item {
                    id: door
                    required property var modelData
                    required property int index
                    readonly property bool sel: hub.door === index

                    width: Math.round(hub.width * 0.15)
                    height: Math.round(hub.height * 0.26)
                    // hover grows sharp (owner 12-04): this item keeps its layout size; `doorFace` below is its real, whole-pixel size
                    property real hv: door.sel ? 1.0 : 0.94
                    Behavior on hv {
                        NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic }
                    }
                    opacity: door.sel ? 1.0 : 0.5
                    Behavior on opacity {
                        NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic }
                    }

                    Item {
                        id: doorFace
                        anchors.centerIn: parent
                        width: Theme.grow(parent.width, door.hv); height: Theme.grow(parent.height, door.hv)
                        // The open door's ink, bled past the rim. This is the
                        // only thing on the home screen that says "this one".
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -Math.round(door.height * 0.055)
                            radius: Theme.r3
                            color: Theme.soften(door.modelData.ink, 0.11)
                            opacity: door.sel ? 1 : 0
                            Behavior on opacity {
                                NumberAnimation { duration: Theme.durQuick }
                            }
                        }
                        // Glass on the stars — the Floor's own material, so the
                        // Headliner sky stays visible through the card.
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.r3
                            color: Theme.soften(Theme.void_, 0.62)
                            border.width: 2
                            border.color: door.sel ? door.modelData.ink
                                                   : Theme.soften(Theme.lookSeam, 0.75)
                            Behavior on border.color {
                                ColorAnimation { duration: Theme.durQuick }
                            }
                        }
                        Column {
                            anchors.centerIn: parent
                            width: parent.width - Math.round(door.width * 0.14)
                            spacing: Math.round(door.height * 0.065)

                            Text {
                                renderType: Theme.textCrisp
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: String(door.modelData.title)
                                color: door.modelData.ink
                                font.family: Theme.uiFont(Math.round(hub.height * 0.050))
                                font.pixelSize: Math.round(hub.height * 0.050 * door.hv)
                                font.weight: Theme.wTitle
                                font.letterSpacing: 4
                            }
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.round(door.width * 0.30 * door.hv)
                                height: 2
                                radius: 1
                                color: door.modelData.ink
                                opacity: door.sel ? 0.95 : 0.55
                                Behavior on opacity {
                                    NumberAnimation { duration: Theme.durQuick }
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: String(door.modelData.sub)
                                color: Theme.textMuted
                                font.family: Theme.uiFont(Math.round(hub.height * 0.0135))
                                font.pixelSize: Math.round(hub.height * 0.0135 * door.hv)
                                font.letterSpacing: 3
                                wrapMode: Text.WordWrap
                            }
                        }
                    }



                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: if (hovered) hub.pickDoor(door.index)
                    }
                    TapHandler {
                        onTapped: {
                            hub.pickDoor(door.index)
                            hub.enter(String(door.modelData.id))
                        }
                    }
                }
            }
        }

        // Ten-foot affordance: a remote has no tooltips.
        Text {
            renderType: Theme.textCrisp
            anchors.right: doorRow.right
            anchors.top: doorRow.bottom
            anchors.topMargin: Math.round(hub.height * 0.045)
            text: qsTr("←  →   CHOOSE          ENTER   OPEN          H   HOME")
            color: Theme.textDim
            font.family: Theme.uiFont(Math.round(hub.height * 0.0125))
            font.pixelSize: Math.round(hub.height * 0.0125)
            font.letterSpacing: 4
        }
    }

    Item {
        visible: hub.page === "games"
        enabled: visible
        z: 2
        anchors.fill: parent
        FloorPageGames {
            id: gamesView
            anchors.fill: parent
            anchors.margins: Theme.s8
            onBackRequested: hub.goHome()
        }
    }
    Item {
        visible: hub.page === "movies"
        enabled: visible
        z: 2
        anchors.fill: parent
        FloorPageMovies {
            id: moviesView
            anchors.fill: parent
            anchors.margins: Theme.s8
            onBackRequested: hub.goHome()
        }
    }
    Item {
        visible: hub.page === "music"
        enabled: visible
        z: 2
        anchors.fill: parent
        FloorPageMusic {
            id: musicView
            anchors.fill: parent
            onBackRequested: hub.goHome()
        }
    }
}
