// StoreHeader — the toolbar: Back / Forward, where you are, the status line, and on the
// right the search field (Ctrl+F or /), Check for updates and the Store menu.
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

AppBar {
    id: hd
    property var store: null
    readonly property var s: hd.store
    property alias field: qField

    readonly property string where: {
        if (!hd.s) return "";
        if (hd.s.detailApp) return hd.s.detailApp.label || hd.s.detailApp.name || hd.s.detailApp.id;
        var p = hd.s.page;
        if (p === "home") return qsTr("Home");
        if (p === "browse") return hd.s.browseLabel;
        if (p === "search") return qsTr("Search");
        if (p === "installed") return qsTr("Installed");
        if (p === "updates") return qsTr("Updates");
        if (p === "history") return qsTr("History");
        if (p === "sources") return qsTr("Sources & upkeep");
        return "";
    }

    // Back (Alt+←, Backspace, the mouse's Back button) and Forward (Alt+→, the mouse's Forward button)
    AppGhost {
        icon: "chev"
        rotation: 180
        objectName: "sf-back"
        visible: hd.s && (hd.s.detailApp !== null || hd.s.navStack.length > 0 || hd.s.fwdStack.length > 0)
        enabled: hd.s && (hd.s.detailApp !== null || hd.s.navStack.length > 0)
        opacity: enabled ? 1 : 0.35
        onTapped: hd.s.back()
    }
    AppGhost {
        icon: "chev"
        objectName: "sf-fwd"
        visible: hd.s && hd.s.fwdStack.length > 0
        onTapped: hd.s.forward()
    }
    ColumnLayout {
        spacing: 0
        Layout.fillWidth: true
        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: hd.where
            color: Theme.swaText
            font.family: Theme.fUi
            font.pixelSize: Theme.tTitle
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            Layout.maximumWidth: 360
        }
        Text {
            renderType: Theme.textCrisp
            visible: text.length > 0
            text: hd.s ? hd.s.status : ""
            color: Theme.swaTextMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            Layout.maximumWidth: 360
        }
    }

    trailing: [
        SetField {
            id: qField
            Layout.preferredWidth: 300
            placeholder: qsTr("Search apps and packages  ( / )")
            onEdited: function (t) { hd.s.setQuery(t); }
            inputItem.Keys.onDownPressed: function (e) { if (!hd.s.focusResults()) { var n = qField.inputItem.nextItemInFocusChain(true); if (n) n.forceActiveFocus(); } e.accepted = true; }
            inputItem.Keys.onReturnPressed: function (e) { hd.s.setQuery(qField.text); hd.s.runSearch(); e.accepted = true; }
            FieldMenu { target: qField.inputItem }
        },
        AppGhost {
            icon: "refresh"
            on: hd.s && hd.s.updChecking
            onTapped: { hd.s.loadUpdates(true); }
        },
        AppGhost {
            icon: "more"
            onTapped: hd.s.moreMenu()
        }
    ]
}
