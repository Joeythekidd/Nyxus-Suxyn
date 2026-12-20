pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import "PhotosWorld.js" as World

// PLACES · where the pictures were taken, on a world map that never leaves the computer: the land is
// Natural Earth's outline (public domain) baked into PhotosWorld.js, the town names come from a table that
// ships with the app (photos-io.py geocode). No map tiles, no network, no location sent anywhere.
//
// Pins are the pictures themselves (the latest one taken there) with a count; pins that would overlap at
// this zoom gather into one. Click a pin to zoom into a group or open a place; wheel / pinch / +− zoom at
// the pointer, drag pans, double-click zooms in, 0 fits everything. The list on the right names every
// place and country.
Item {
    id: map

    required property var lib
    signal picked(var place)
    signal countryPicked(string country)

    // view: world units are 3600 x 1800 (x = (lon + 180) * 10, y = (90 - lat) * 10)
    property real zoom: 0.3
    property real ox: 0                     // screen x of world x = 0
    property real oy: 0
    readonly property real minZoom: Math.max(0.05, Math.min(stageW / World.W, map.height / World.H) * 0.98)
    readonly property real stageW: map.width - (listOn ? listW + Theme.s5 : 0)
    property bool listOn: map.width > 760
    readonly property real listW: 270
    property int hoverPin: -1
    property string focusPlace: ""

    function wx(lon) { return (lon + 180) * 10; }
    function wy(lat) { return (90 - lat) * 10; }
    function clampView() {
        var w = World.W * map.zoom, h = World.H * map.zoom;
        map.ox = w <= map.stageW ? (map.stageW - w) / 2 : Math.min(0, Math.max(map.stageW - w, map.ox));
        map.oy = h <= map.height ? (map.height - h) / 2 : Math.min(0, Math.max(map.height - h, map.oy));
    }
    function zoomAt(f, sx, sy) {
        var nz = Math.max(map.minZoom, Math.min(40, map.zoom * f));
        var wxp = (sx - map.ox) / map.zoom, wyp = (sy - map.oy) / map.zoom;
        map.zoom = nz;
        map.ox = sx - wxp * nz;
        map.oy = sy - wyp * nz;
        map.clampView();
    }
    // fit a box of world units (with a margin), never closer than a city
    function fitBox(x0, y0, x1, y1) {
        // room for a pin (56 px tall, above its point) and its name all round, in SCREEN pixels
        var padX = 70, padTop = 90, padBottom = 70;
        var w = Math.max(80, x1 - x0), h = Math.max(50, y1 - y0);
        map.zoom = Math.max(map.minZoom, Math.min(12, Math.min((map.stageW - 2 * padX) / w, (map.height - padTop - padBottom) / h)));
        map.ox = map.stageW / 2 - (x0 + x1) / 2 * map.zoom;
        map.oy = (map.height + padTop - padBottom) / 2 - (y0 + y1) / 2 * map.zoom;
        map.clampView();
    }
    function fitAll() {
        var ps = map.lib.places || [];
        if (!ps.length) { map.zoom = map.minZoom; map.clampView(); return; }
        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
        for (var i = 0; i < ps.length; i++) {
            var x = map.wx(ps[i].lon), y = map.wy(ps[i].lat);
            x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
        }
        map.fitBox(x0, y0, x1, y1);
    }
    function focusOn(pl) {
        map.focusPlace = pl.place + "|" + pl.country;
        var x = map.wx(pl.lon), y = map.wy(pl.lat);
        map.fitBox(x - 25, y - 15, x + 25, y + 15);
    }
    onWidthChanged: Qt.callLater(map.fitAll)
    onHeightChanged: Qt.callLater(map.fitAll)
    Connections { target: map.lib; function onPlacesChanged() { Qt.callLater(map.fitAll); } }

    // pins that would overlap at this zoom gather into one (biggest place first)
    readonly property var clusters: {
        var ps = (map.lib.places || []).slice().sort(function (a, b) { return b.n - a.n; });
        var out = [], R = 58;
        for (var i = 0; i < ps.length; i++) {
            var sx = map.ox + map.wx(ps[i].lon) * map.zoom, sy = map.oy + map.wy(ps[i].lat) * map.zoom, joined = false;
            for (var k = 0; k < out.length; k++) {
                if (Math.abs(out[k].sx - sx) < R && Math.abs(out[k].sy - sy) < R) {
                    out[k].places.push(ps[i]); out[k].n += ps[i].n; joined = true; break;
                }
            }
            if (!joined) out.push({ sx: sx, sy: sy, n: ps[i].n, places: [ps[i]], lead: ps[i] });
        }
        return out;
    }

    // ── the sea and the land ──
    Item {
        id: stage
        width: map.stageW
        height: map.height
        clip: true
        RoseFace {
            asWell: true; roseRadius: Theme.rPlate
            anchors.fill: parent
            radius: Theme.r3
            color: Theme.soften(Theme.swaVoid, 0.62)
            border.width: Theme.hair
            border.color: Theme.soften(Theme.swaSeamInk, Theme.aRule)
        }
        Item {
            id: world
            x: map.ox; y: map.oy
            width: World.W; height: World.H
            transformOrigin: Item.TopLeft
            scale: map.zoom
            // the graticule: every 30 degrees
            Repeater {
                model: 11
                delegate: Rectangle { required property int index; x: (index + 1) * 300; y: 0; width: 1.2 / map.zoom; height: World.H; color: Theme.swaSeam(0.10) }
            }
            Repeater {
                model: 5
                delegate: Rectangle { required property int index; x: 0; y: (index + 1) * 300; width: World.W; height: 1.2 / map.zoom; color: Theme.swaSeam(0.10) }
            }
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: Theme.soften(Theme.swaAccFill, 0.16)
                    strokeColor: Theme.soften(Theme.swaAccFill, 0.42)
                    strokeWidth: map.strokeW
                    joinStyle: ShapePath.RoundJoin
                    fillRule: ShapePath.WindingFill
                    PathSvg { path: World.LAND }
                }
            }
        }
        readonly property real dummy: 0

        // ── pins ──
        Repeater {
            model: map.clusters
            delegate: Item {
                id: pin
                required property var modelData
                required property int index
                readonly property var lead: pin.modelData.lead
                readonly property bool hot: map.hoverPin === pin.index
                readonly property bool focused: pin.modelData.places.some(function (p) { return p.place + "|" + p.country === map.focusPlace; })
                readonly property string th: (pin.lead.cover && map.lib.thumbs[pin.lead.cover]) || pin.lead.th || ""
                Component.onCompleted: if (!pin.th.length && pin.lead.cover) map.lib.need(pin.lead.cover)
                x: pin.modelData.sx - width / 2
                y: pin.modelData.sy - height - 6
                width: 56; height: 56
                z: pin.hot || pin.focused ? 10 : 1
                scale: pin.hot ? 1.12 : 1
                Behavior on scale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                // the pointer under the pin
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height - 5
                    width: 10; height: 10; rotation: 45
                    color: pin.focused ? Theme.swaAccInk : Theme.swaTextValue
                }
                SmoothRect {
                    anchors.fill: parent
                    radius: Theme.r2 + 2
                    color: pin.focused ? Theme.swaAccInk : Theme.swaTextValue
                }
                PhotosTile {
                    anchors.fill: parent
                    anchors.margins: 3
                    src: pin.th
                    radius: Theme.r2
                    showMarks: false
                }
                // how many
                Rectangle {
                    x: parent.width - width / 2 - 4; y: -height / 2 + 4
                    width: Math.max(22, cnt.implicitWidth + 10); height: 22; radius: 11
                    color: Theme.swaAccInk
                    border.width: 1
                    border.color: Theme.mxBleed ? "transparent" : Theme.swaVoid
                    Text {
                        id: cnt
                        anchors.centerIn: parent
                        text: pin.modelData.n
                        color: Theme.swaVoid
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tCaption
                        font.weight: Font.Bold
                        renderType: Theme.textCrisp
                    }
                }
                // the name, under the pointer
                Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.86); SwaPool {}
                    visible: pin.hot || pin.focused || map.zoom > 1.2
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.bottom
                    anchors.topMargin: 8
                    width: nm.implicitWidth + 2 * Theme.s3
                    height: nm.implicitHeight + Theme.s2
                    radius: Theme.r1
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.86)
                    Text {
                        id: nm
                        anchors.centerIn: parent
                        text: pin.modelData.places.length > 1 ? pin.lead.place + qsTr(" +%1").arg(pin.modelData.places.length - 1) : pin.lead.place
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        font.weight: Font.DemiBold
                        renderType: Theme.textCrisp
                    }
                }
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: map.hoverPin = hovered ? pin.index : (map.hoverPin === pin.index ? -1 : map.hoverPin)
                }
                TapHandler {
                    onTapped: {
                        var ps = pin.modelData.places;
                        if (ps.length === 1) { map.picked(ps[0]); return; }
                        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
                        for (var i = 0; i < ps.length; i++) {
                            var x = map.wx(ps[i].lon), y = map.wy(ps[i].lat);
                            x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
                        }
                        map.fitBox(x0, y0, x1, y1);
                    }
                }
            }
        }

        // pan / zoom
        MouseArea {
            anchors.fill: parent
            z: -1
            property real lx: 0
            property real ly: 0
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: function (m) { lx = m.x; ly = m.y; map.forceActiveFocus(); }
            onPositionChanged: function (m) { map.ox += m.x - lx; map.oy += m.y - ly; lx = m.x; ly = m.y; map.clampView(); }
            onDoubleClicked: function (m) { map.zoomAt(2, m.x, m.y); }
            onWheel: function (w) {
                var d = w.angleDelta.y !== 0 ? w.angleDelta.y : w.pixelDelta.y * 4;
                map.zoomAt(Math.pow(1.0018, d), w.x, w.y);
            }
        }
        PinchHandler {
            target: null
            onScaleChanged: function (delta) { map.zoomAt(delta, centroid.position.x, centroid.position.y); }
        }

        // zoom capsule
        PhotosGlass {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: Theme.s4
            width: zrow.implicitWidth + Theme.s3 * 2
            height: 44
            Row {
                id: zrow
                anchors.centerIn: parent
                spacing: 2
                PhotosBtn { icon: "minus"; size: 34; tip: qsTr("Zoom out (−)"); onTapped: map.zoomAt(1 / 1.6, map.stageW / 2, map.height / 2) }
                PhotosBtn { icon: "plus"; size: 34; tip: qsTr("Zoom in (+)"); onTapped: map.zoomAt(1.6, map.stageW / 2, map.height / 2) }
                PhotosBtn { icon: "globe"; size: 34; tip: qsTr("Show every place (0)"); onTapped: map.fitAll() }
                PhotosBtn { icon: "list"; size: 34; on: map.listOn; tip: qsTr("The list of places"); onTapped: map.listOn = !map.listOn }
            }
        }
        Text {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.s3
            text: qsTr("Map: Natural Earth · offline")
            color: Theme.swaTextLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro + 1
            renderType: Theme.textCrisp
        }
        SetEmpty {
            visible: map.lib.loaded && (map.lib.places || []).length === 0
            anchors.centerIn: parent
            width: Math.min(420, parent.width - 48)
            icon: "globe"
            title: qsTr("No located pictures")
            text: qsTr("Pictures whose camera or phone saved where they were taken (GPS) are placed on this map.")
        }
    }
    readonly property real strokeW: 1.1 / Math.max(0.05, map.zoom)

    // ── the list of places ──
    PhotosGlass {
        visible: map.listOn
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: map.listW
        radius: Theme.r3
        strength: 0.7
        ListView {
            id: plist
            anchors.fill: parent
            anchors.margins: Theme.s3
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            model: map.lib.places
            header: Column {
                width: plist.width
                spacing: Theme.s2
                bottomPadding: Theme.s3
                AppCap { width: parent.width; label: qsTr("Countries") }
                Flow {
                    width: parent.width
                    spacing: Theme.s2
                    Repeater {
                        model: map.lib.countries
                        delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                            plain: true; roseRadius: height / 2; small: true; pressed: rfTap1.pressed; hot: chipH.hovered
                            id: chip
                            required property var modelData
                            width: chipT.implicitWidth + 2 * Theme.s3
                            height: 26
                            radius: 13
                            color: chipH.hovered ? Theme.soften(Theme.swaAccFill, 0.22) : Theme.soften(Theme.swaWashInk, 0.06)
                            Text {
                                id: chipT
                                anchors.centerIn: parent
                                text: chip.modelData.country + "  " + chip.modelData.n
                                color: Theme.swaTextValue
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption + 1
                                renderType: Theme.textCrisp
                            }
                            HoverHandler { id: chipH; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: rfTap1; onTapped: map.countryPicked(chip.modelData.country) }
                        }
                    }
                }
                AppCap { width: parent.width; label: qsTr("Places") }
            }
            delegate: Item {
                id: prow
                required property var modelData
                width: plist.width
                height: 52
                readonly property string th: (prow.modelData.cover && map.lib.thumbs[prow.modelData.cover]) || prow.modelData.th || ""
                Component.onCompleted: if (!prow.th.length && prow.modelData.cover) map.lib.need(prow.modelData.cover)
                HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: prowH.hovered }
                SmoothRect { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.18); SwaPool {}
                    anchors.fill: parent
                    visible: map.focusPlace === prow.modelData.place + "|" + prow.modelData.country
                    radius: Theme.r2
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.18)
                }
                PhotosTile {
                    x: Theme.s2; y: 6
                    width: 40; height: 40
                    src: prow.th
                    radius: Theme.r1
                    showMarks: false
                }
                Column {
                    x: 40 + Theme.s4
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - Theme.s2
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: prow.modelData.place
                        color: Theme.swaTextValue
                        font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                        renderType: Theme.textCrisp
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: (prow.modelData.country ? prow.modelData.country + "  ·  " : "") + (prow.modelData.n === 1 ? qsTr("1 item") : qsTr("%1 items").arg(prow.modelData.n))
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                }
                HoverHandler { id: prowH; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: map.focusOn(prow.modelData)
                    onDoubleTapped: map.picked(prow.modelData)
                }
            }
        }
    }

    // keys: + − zoom, arrows pan, 0 fits, Enter opens the focused place
    focus: true
    Keys.onPressed: function (e) {
        var cx = map.stageW / 2, cy = map.height / 2;
        if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) map.zoomAt(1.5, cx, cy);
        else if (e.key === Qt.Key_Minus) map.zoomAt(1 / 1.5, cx, cy);
        else if (e.key === Qt.Key_0) map.fitAll();
        else if (e.key === Qt.Key_Left) { map.ox += 80; map.clampView(); }
        else if (e.key === Qt.Key_Right) { map.ox -= 80; map.clampView(); }
        else if (e.key === Qt.Key_Up) { map.oy += 80; map.clampView(); }
        else if (e.key === Qt.Key_Down) { map.oy -= 80; map.clampView(); }
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && map.focusPlace.length) {
            var ps = map.lib.places;
            for (var i = 0; i < ps.length; i++) if (ps[i].place + "|" + ps[i].country === map.focusPlace) { map.picked(ps[i]); break; }
        } else { e.accepted = false; return; }
        e.accepted = true;
    }
}
