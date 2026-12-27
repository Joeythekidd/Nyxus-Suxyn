pragma ComponentBehavior: Bound
import ".."
import QtQuick

// ── QUICK LOOK (Space) ───────────────────────────────────────────
// The shared preview (QuickLook.qml) over the Files window, and so over every Open and Save dialog. A folder, an archive
// and a file without a preview show what the preview pane shows (FiInfoView).
QuickLook {
    id: previewLayer
    required property var win
    anchors.fill: parent
    shown: previewLayer.win.previewPath.length > 0
    path: previewLayer.win.previewPath
    info: previewLayer.win.previewData
    onClosed: previewLayer.win.closePreview()
    onOpened: function (p) { previewLayer.win.closePreview(); previewLayer.win.runOp(["open", p], null); }
    panel: Component { StartSlab { cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.swaElevated } }
    more: Component {
        FiInfoView {
            win: previewLayer.win
            big: true
            d: previewLayer.win.previewData
            pane: previewLayer.win.ap
        }
    }

    // It takes the keys while it is up (the pages and the player are its own, the rest is the window's) and gives them
    // back to whatever had them.
    property Item before: null
    onVisibleChanged: {
        if (previewLayer.visible) {
            const w = previewLayer.Window.window;
            previewLayer.before = w ? w.activeFocusItem : null;
            previewLayer.forceActiveFocus();
        } else if (previewLayer.before) {
            if (previewLayer.activeFocus) previewLayer.before.forceActiveFocus();
            previewLayer.before = null;
        }
    }
    Keys.onPressed: function (e) {
        e.accepted = previewLayer.key(e.key, e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) || previewLayer.win.handleKey(e);
    }
}
