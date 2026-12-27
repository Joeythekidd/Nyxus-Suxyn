pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

// A weather picture for the widget styles that have no card: the theme's own drawing (LookIcons.Sign). On a bright
// wallpaper a white cloud has no edge, so there it gets a fine line round it (`edge` 0 .. 1) in the dark colour of the
// words. The line lies behind the drawing, so only its outer half is seen.
Item {
    id: ws
    property string name: ""
    property real box: 24
    property color ink: "white"
    property real edge: 0
    property color edgeInk: "#0C1722"
    readonly property real wide: ws.box >= 40 ? 1.5 : 1.25           // px outside the drawing
    width: ws.box; height: ws.box
    Shape {
        id: rim
        visible: ws.edge > 0 && sg.drawn
        opacity: ws.edge
        width: ws.box; height: ws.box
        preferredRendererType: Shape.CurveRenderer
        component Rim: ShapePath {
            id: rm
            property int part: 0
            strokeColor: sg.d(rm.part) === "" ? "transparent" : ws.edgeInk; strokeWidth: ws.wide * 2; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
            scale: sg.k
            PathSvg { path: sg.d(rm.part) }
        }
        Rim { part: 0 }
        Rim { part: 1 }
        Rim { part: 2 }
        Rim { part: 3 }
    }
    LookIcons.Sign { id: sg; name: ws.name; box: ws.box; ink: ws.ink }
    NyxIcon { visible: !sg.drawn; anchors.centerIn: parent; name: /clear/.test(ws.name) ? "sun" : "cloud"; size: Math.round(ws.box * 0.8); color: ws.ink }
}
