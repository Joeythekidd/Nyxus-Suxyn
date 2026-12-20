// qs-loadtest-pages.qml — probe used by tests/qs-loadtest.sh: loads every file in pagelist.txt in a Loader and logs its status (1 = Ready).
import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true
        implicitWidth: 1000; implicitHeight: 700
        property var files: []
        property int i: 0
        Loader { id: ld; anchors.fill: parent }
        Timer {
            interval: 500; running: true; repeat: true
            onTriggered: {
                if (w.i > 0) console.log("PAGE " + w.files[w.i-1] + " status=" + ld.status);
                if (w.i >= w.files.length) { Qt.quit(); return; }
                ld.setSource(Qt.resolvedUrl(w.files[w.i]), {});
                w.i++;
            }
        }
        Component.onCompleted: {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", Qt.resolvedUrl("pagelist.txt"), false);
            xhr.send();
            w.files = xhr.responseText.split("\n").filter(function (x) { return x.length > 0; });
        }
    }
}
