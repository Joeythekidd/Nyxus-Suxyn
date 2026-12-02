// StoreRail — the Store's left rail on the kit's AppRail: Discover, Library
// (Installed / Updates / History, with counts), every category with its app
// count, and the three sources. Up / Down walk it, Enter opens.
import ".."
import QtQuick
import QtQuick.Layouts

AppRail {
    id: rail
    property var store: null
    readonly property var s: rail.store

    function catCount(c) {
        var n = 0;
        for (var i = 0; i < c.apps.length; i++) if (rail.s.sourceOk(c.apps[i])) n++;
        return n;
    }
    function srcCount(k) {
        var n = 0, l = rail.s.catalogList;
        for (var i = 0; i < l.length; i++) {
            var a = l[i], sk = rail.s.srcKind(a);
            if (sk === "nyxus") sk = "pacman";
            if (sk === k) { n++; continue; }
            for (var j = 0; j < (a.alt || []).length; j++) if (a.alt[j].source === k) { n++; break; }
        }
        return n;
    }

    AppNav { cap: qsTr("Discover") }
    AppNav {
        icon: "home"; label: qsTr("Home")
        current: rail.s.page === "home" && !rail.s.detailApp
        onTapped: rail.s.go("home")
    }

    AppNav { cap: qsTr("Library") }
    AppNav {
        icon: "box"; label: qsTr("Installed")
        count: rail.s.instLoaded ? String(rail.s.installedApps) : ""
        current: rail.s.page === "installed" && !rail.s.detailApp
        onTapped: rail.s.go("installed")
    }
    AppNav {
        icon: "refresh"; label: qsTr("Updates")
        count: rail.s.updChecking ? "…" : (rail.s.shownUpdates.length > 0 ? String(rail.s.shownUpdates.length) : "")
        badge: !rail.s.updChecking && rail.s.shownUpdates.length > 0
        current: rail.s.page === "updates" && !rail.s.detailApp
        onTapped: rail.s.go("updates")
    }
    AppNav {
        icon: "clock"; label: qsTr("History")
        current: rail.s.page === "history" && !rail.s.detailApp
        onTapped: rail.s.go("history")
    }

    AppNav { cap: qsTr("Categories") }
    Repeater {
        model: rail.s.categories
        delegate: AppNav {
            required property var modelData
            Layout.fillWidth: true
            icon: modelData.icon || "apps"
            label: modelData.name
            count: String(rail.catCount(modelData))
            current: rail.s.page === "browse" && rail.s.browseKind === "category" && rail.s.browseId === modelData.id && !rail.s.detailApp
            onTapped: rail.s.browse("category", modelData.id, modelData.name)
        }
    }

    AppNav { cap: qsTr("Sources") }
    AppNav {
        icon: "box"; label: qsTr("Arch repositories")
        count: String(rail.srcCount("pacman"))
        current: rail.s.page === "browse" && rail.s.browseKind === "source" && rail.s.browseId === "pacman" && !rail.s.detailApp
        onTapped: rail.s.browse("source", "pacman", qsTr("Arch repositories"))
    }
    AppNav {
        visible: rail.s.hasAurHelper && rail.s.includeAur
        icon: "user"; label: qsTr("AUR")
        count: String(rail.srcCount("aur"))
        current: rail.s.page === "browse" && rail.s.browseKind === "source" && rail.s.browseId === "aur" && !rail.s.detailApp
        onTapped: rail.s.browse("source", "aur", qsTr("AUR"))
    }
    AppNav {
        visible: rail.s.hasFlatpak && rail.s.includeFlatpak
        icon: "layers"; label: qsTr("Flathub")
        count: String(rail.srcCount("flatpak"))
        current: rail.s.page === "browse" && rail.s.browseKind === "source" && rail.s.browseId === "flatpak" && !rail.s.detailApp
        onTapped: rail.s.browse("source", "flatpak", qsTr("Flathub"))
    }
    AppNav {
        icon: "disk"; label: qsTr("Sources & upkeep")
        current: rail.s.page === "sources" && !rail.s.detailApp
        onTapped: rail.s.go("sources")
    }
    Item { Layout.preferredHeight: Theme.s5 }
}
