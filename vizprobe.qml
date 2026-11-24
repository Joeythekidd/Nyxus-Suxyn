import Quickshell
import QtQuick
ShellRoot {
  FloatingWindow {
    visible: true; implicitWidth: 900; implicitHeight: 420
    color: "#150d0c"
    Column {
      anchors.fill: parent; anchors.margins: 16; spacing: 12
      Row {
        spacing: 14
        MediaArt { width: 120; height: 120; art: ""; seed: "Planet Rock" }
        MediaArt { width: 120; height: 120; art: ""; seed: "Ember Drift" }
        MediaArt { width: 120; height: 120; art: ""; seed: "Kill Da DJ" }
        MediaArt { width: 120; height: 120; art: "/home/gowski/.cache/nyxus/media-art/a5ac4cc8b18e6d6db3e9276c6e7cd1b4d47da301.jpg"; seed: "real" }
      }
      MediaViz { width: 860; height: 180; mode: "bars" }
    }
    Component.onCompleted: console.log("PROBE OK spectrum=" + (Beat.spectrum ? Beat.spectrum.length : -1))
  }
}
