pragma ComponentBehavior: Bound
// ReaderSpines.qml - T-0265: the library as it would stand on a shelf.
//
// Every book is a spine on one long hairline. How tall it stands is how long it is to read (the same measure as "Words
// read": a page is about 280 words, a minute about 230), and the light in it climbs from the foot as far as it has been
// read: copper while it is being read, quiet once it is finished. A book whose length nobody knows yet (never opened)
// stands as an empty outline, lower than every measured one, and claims nothing. The book in hand carries a bright dot.
// It draws the books it is given, in their order, and only as many as have the room (the last ones are left out whole).
import QtQuick

Item {
    id: sp
    property var books: []
    property string hand: ""                     // the path of the book in hand
    property int current: -1
    signal picked(int i)
    signal open(var b)
    signal context(var b, real gx, real gy)

    function minutesOf(b) { return (b.words || (b.pages || 0) * 280) / 230; }
    readonly property real longest: { var m = 0; for (var i = 0; i < sp.books.length; i++) m = Math.max(m, sp.minutesOf(sp.books[i])); return m; }
    readonly property int gap: Theme.s2
    // with few books each spine is broad enough to carry its title straight, and they share the whole board evenly
    readonly property int broad: Math.max(96, Math.min(200, Math.round(sp.tall * 0.9)))
    readonly property int spineW: Math.max(24, Math.min(sp.broad, Math.floor((sp.width + sp.gap) / Math.max(1, sp.books.length)) - sp.gap))
    readonly property int fits: Math.max(0, Math.min(sp.books.length, Math.floor((sp.width + sp.gap) / (sp.spineW + sp.gap))))
    readonly property bool loose: sp.spineW === sp.broad
    readonly property real between: sp.loose ? Math.max(sp.gap, (sp.width - sp.fits * sp.spineW) / (sp.fits + 1)) : sp.gap
    readonly property int floorY: sp.height - Theme.s5          // the board they stand on
    readonly property int tall: Math.max(0, sp.floorY - Theme.s4)
    function heightOf(b) { var m = sp.minutesOf(b); return Math.round(sp.tall * (m > 0 && sp.longest > 0 ? 0.45 + 0.55 * m / sp.longest : 0.36)); }

    FontMetrics { id: ttlM; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
    Repeater {
        model: sp.books.slice(0, sp.fits)
        Item {
            id: one
            objectName: "spine"
            required property var modelData
            required property int index
            readonly property bool known: sp.minutesOf(one.modelData) > 0
            readonly property real read: Math.max(0, Math.min(1, one.modelData.finished ? 1 : one.modelData.progress || 0))
            readonly property bool hand: one.modelData.path === sp.hand
            x: Math.round((sp.loose && sp.between > sp.gap ? sp.between : 0) + one.index * (sp.spineW + sp.between))
            y: sp.floorY - height
            width: sp.spineW
            height: sp.heightOf(one.modelData)
            Accessible.role: Accessible.Button
            Accessible.name: one.modelData.title + ", " + (one.modelData.finished ? qsTr("Finished") : one.read > 0.001 ? qsTr("%1% read").arg(Math.max(1, Math.round(one.read * 100))) : qsTr("New"))
            Accessible.onPressAction: sp.picked(one.index)
            Rectangle {
                anchors.fill: parent
                topLeftRadius: 3; topRightRadius: 3; antialiasing: true
                gradient: Gradient {
                    GradientStop { position: 0; color: one.known ? Theme.swaJet : "transparent" }
                    GradientStop { position: 1; color: one.known ? Theme.swaOnyx : "transparent" }
                }
                border.width: 1
                border.color: one.index === sp.current ? Theme.swaIcePrime : Theme.soften(Theme.wineLine, spHov.hovered ? 1 : one.known ? 0.8 : 0.45)
            }
            Rectangle {
                visible: one.read > 0
                x: 1; width: parent.width - 2
                height: Math.max(2, Math.round((parent.height - 2) * one.read)); y: parent.height - 1 - height
                topLeftRadius: one.read === 1 ? 2 : 0; topRightRadius: topLeftRadius
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.soften(one.modelData.finished ? Theme.meterWine : Theme.meterCopper, one.modelData.finished ? 0.75 : 0.62) }
                    GradientStop { position: 1; color: Theme.soften(Theme.meterWine, 0.35) }
                }
            }
            Rectangle { visible: one.read > 0 && one.read < 1; x: 1; width: parent.width - 2; height: 1; y: parent.height - 1 - Math.max(2, Math.round((parent.height - 2) * one.read)); color: Theme.meterCopper }
            // the title down the spine, as on a printed one
            Text {
                id: ttl
                anchors.centerIn: parent
                readonly property bool straight: sp.spineW >= 110
                rotation: ttl.straight ? 0 : 90
                width: ttl.straight ? one.width - 2 * Theme.s4 : one.height - 2 * Theme.s4
                height: ttl.straight ? one.height - 2 * Theme.s4 : implicitHeight
                horizontalAlignment: Text.AlignLeft
                textFormat: Text.PlainText
                text: one.modelData.title
                color: one.modelData.missing || !one.known ? Theme.swaTextLabel : Theme.swaTextValue
                font.family: Theme.fUi; font.pixelSize: sp.spineW >= 34 ? Theme.tLabel : Theme.tMicro
                font.weight: one.hand ? Font.DemiBold : Font.Normal
                wrapMode: Text.WordWrap; maximumLineCount: Math.max(1, Math.floor((ttl.straight ? ttl.height : sp.spineW - Theme.s4) / ttlM.lineSpacing))          // as many lines as the spine has room for
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Rectangle {
                visible: one.hand
                anchors.horizontalCenter: parent.horizontalCenter
                y: -Theme.s4
                width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.swaIcePrime
                Rectangle { anchors.centerIn: parent; width: 11; height: 11; radius: 5.5; antialiasing: true; color: Theme.soften(Theme.swaIcePrime, 0.18) }
            }
            HoverHandler { id: spHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: sp.picked(one.index); onDoubleTapped: sp.open(one.modelData) }
            TapHandler {
                acceptedButtons: Qt.RightButton
                gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: function (ep) { sp.picked(one.index); var g = one.mapToItem(null, ep.position.x, ep.position.y); sp.context(one.modelData, g.x, g.y); }
            }
        }
    }
    Rectangle { y: sp.floorY; width: sp.width; height: 1; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
}
