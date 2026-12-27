// StoreSources — where software comes from and keeping it tidy.
//   left:  the Arch repositories (packages, last sync), the AUR helper,
//          Flatpak remotes, then the Store's own preferences (show AUR /
//          Flatpak, ask before installing, start page) on SettingsStore keys
//   right: upkeep — package cache (clean up, keep two versions), unneeded
//          packages (remove), disk space; automatic updates (the daily
//          nyxus-autoupdate.timer, its runs, Settings ▸ Updates)
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

Flickable {
    id: so
    property var store: null
    readonly property var s: so.store
    readonly property bool loadFailed: !!so.s && !so.s.srcLoaded && !so.s.srcLoading && so.s.srcLoadError !== ""
    readonly property var d: so.s ? so.s.sources : ({})
    readonly property var au: so.s ? so.s.autoupdate : ({})
    clip: true
    contentWidth: width
    contentHeight: body.implicitHeight + Theme.s8
    boundsBehavior: Flickable.StopAtBounds
    ScrollRail { flick: so }
    Connections { target: so.s; function onPvScrollYChanged() { if (so.s.pvScrollY >= 0) so.contentY = Math.min(so.s.pvScrollY, Math.max(0, so.contentHeight - so.height)); } }

    SetEmpty {
        visible: so.loadFailed
        width: so.width - Theme.s5; height: 300
        error: true
        icon: "warn"
        title: qsTr("Couldn't read the sources")
        text: so.s ? qsTr("%1. Nothing was changed.").arg(so.s.srcLoadError) : ""
        SetButton { small: true; icon: "refresh"; objectName: "sf-sources-retry"; text: qsTr("Try again"); Layout.alignment: Qt.AlignHCenter; onClicked: so.s.loadSources() }
    }

    RowLayout {
        id: body
        visible: !so.loadFailed
        width: so.width - Theme.s5
        spacing: Theme.s7

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Theme.s3

            AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Arch repositories") }
            Text {
                renderType: Theme.textCrisp
                visible: so.s && so.s.srcLoading
                text: qsTr("Reading the package databases…")
                color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            }
            Repeater {
                model: so.d.repos || []
                delegate: Item {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    RoseFace { asWell: true; roseRadius: Theme.rPlate; anchors.fill: parent; radius: Theme.r2; color: Theme.soften(Theme.swaVoid, 0.28); border.width: Theme.hair; border.color: Theme.soften(Theme.swaWashInk, Theme.aWash) }
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                        spacing: Theme.s5
                        SetGlyph { mx: Theme.mx; name: modelData.name === "nyxus" ? "shieldok" : "box"; size: 16; color: modelData.name === "nyxus" ? Theme.swaPlum : Theme.swaAccInk }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            spacing: 0
                            Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: modelData.name === "nyxus" ? qsTr("nyxus (signed Nyxus channel)") : modelData.name
                                   color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold }
                            Text { renderType: Theme.textCrisp; text: qsTr("%1 packages").arg(modelData.packages)
                                   color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
                        }
                        Text { renderType: Theme.textCrisp; text: modelData.synced ? qsTr("synced %1").arg(so.s.fmtAgo(modelData.synced)) : qsTr("never synced")
                               color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                    }
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: qsTr("The lists sync when the system updates (never a partial sync). Mirrors and repositories are set in /etc/pacman.conf.")
                color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap
            }

            AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("AUR"); Layout.topMargin: Theme.s5 }
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                RoseFace { asWell: true; roseRadius: Theme.rPlate; anchors.fill: parent; radius: Theme.r2; color: Theme.soften(Theme.swaVoid, 0.28); border.width: Theme.hair; border.color: Theme.soften(Theme.swaWashInk, Theme.aWash) }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                    spacing: Theme.s5
                    SetGlyph { mx: Theme.mx; name: "user"; size: 16; color: Theme.swaWarnMi }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text { renderType: Theme.textCrisp
                               textFormat: Text.PlainText
                               text: so.d.aurHelper && so.d.aurHelper.name ? qsTr("Helper: %1").arg(so.d.aurHelper.version || so.d.aurHelper.name) : qsTr("No AUR helper installed")
                               color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                        Text { renderType: Theme.textCrisp; Layout.fillWidth: true
                               textFormat: Text.PlainText
                               text: so.d.aurHelper && so.d.aurHelper.name ? qsTr("Community recipes, built on this computer.") : qsTr("Install paru or yay to search and install from the AUR. Until then the AUR stays hidden.")
                               color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                    }
                    SetButton { visible: !(so.d.aurHelper && so.d.aurHelper.name); small: true; ghost: true; icon: "globe"; text: qsTr("About paru")
                                onClicked: so.s.openUrl("https://github.com/Morganamilo/paru") }
                }
            }

            AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Flatpak"); Layout.topMargin: Theme.s5 }
            Repeater {
                model: so.d.flatpakRemotes || []
                delegate: Item {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    RoseFace { asWell: true; roseRadius: Theme.rPlate; anchors.fill: parent; radius: Theme.r2; color: Theme.soften(Theme.swaVoid, 0.28); border.width: Theme.hair; border.color: Theme.soften(Theme.swaWashInk, Theme.aWash) }
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                        spacing: Theme.s5
                        SetGlyph { mx: Theme.mx; name: "layers"; size: 16; color: Qt.color(Theme.swaLitIce[5]) }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: modelData.name + "  ·  " + (modelData.appsError ? qsTr("apps could not be counted") : qsTr("%1 apps").arg(modelData.apps))
                                   color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold }
                            Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: modelData.url + (modelData.options ? "  (" + modelData.options + ")" : "")
                                   color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                    }
                }
            }
            Text {
                renderType: Theme.textCrisp
                visible: so.s && !so.s.hasFlatpak
                text: qsTr("Flatpak is not installed, so Flathub apps are hidden.")
                color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            }

            AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Store preferences"); Layout.topMargin: Theme.s5 }
            Repeater {
                model: [
                    { key: "app_store_include_aur", def: false, title: qsTr("Show AUR packages"), sub: qsTr("Community recipes in search, shelves and updates") },
                    { key: "app_store_aur_unattended", def: false, title: qsTr("Expert: AUR without review"), sub: qsTr("Off: read each build script first, AUR stays out of Update all") },
                    { key: "app_store_include_flatpak", def: true, title: qsTr("Show Flathub apps"), sub: qsTr("Sandboxed apps in search, shelves and updates") },
                    { key: "app_store_confirm_install", def: true, title: qsTr("Ask before installing"), sub: qsTr("Show what an install adds and costs first (uninstalling always asks)") }
                ]
                delegate: Item {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 48
                    RowLayout {
                        anchors.fill: parent
                        spacing: Theme.s5
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: modelData.title; color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                            Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: modelData.sub; color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                        SetSwitch { key: modelData.key; defaultValue: modelData.def }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text { renderType: Theme.textCrisp; text: qsTr("Open on"); color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                    Text { renderType: Theme.textCrisp; text: qsTr("The page the Store shows first"); color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                }
                AppSeg {
                    small: true
                    options: [{ value: "home", label: qsTr("Home") }, { value: "installed", label: qsTr("Installed") }, { value: "updates", label: qsTr("Updates") }]
                    value: so.s ? so.s.landingId : "home"
                    onSelected: function (v) { SettingsStore.setValue("app_store_landing", v === "home" ? "Featured" : v === "installed" ? "Installed" : "Updates"); }
                }
            }
        }

        ColumnLayout {
            Layout.preferredWidth: 340
            Layout.maximumWidth: 340
            Layout.alignment: Qt.AlignTop
            spacing: Theme.s4

            AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Upkeep") }
            AppStats {
                Layout.fillWidth: true
                minTileW: 100
                model: so.s && so.s.srcLoaded ? [
                    { label: qsTr("Package cache"), value: so.s.fmtBytes(so.d.cacheBytes) || "0 B", level: (so.d.cacheBytes || 0) > 5e9 ? 1 : 0 },
                    { label: qsTr("Unneeded"), value: so.d.orphansError ? "—" : String((so.d.orphans || []).length), level: (so.d.orphans || []).length ? 1 : 0 },
                    { label: qsTr("Free on /"), value: so.s.fmtBytes(so.d.diskFree), meter: so.d.diskTotal ? 1 - so.d.diskFree / so.d.diskTotal : -1 }
                ] : []
            }
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: upCol.implicitHeight + 2 * Theme.s5
                RoseFace { asWell: true; roseRadius: Theme.rPlate; anchors.fill: parent; radius: Theme.r2; color: Theme.soften(Theme.swaVoid, 0.34); border.width: Theme.hair; border.color: Theme.soften(Theme.swaWashInk, Theme.aWash) }
                ColumnLayout {
                    id: upCol
                    anchors.fill: parent; anchors.margins: Theme.s5
                    spacing: Theme.s4
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text { renderType: Theme.textCrisp; text: qsTr("Package cache"); color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold }
                            Text { renderType: Theme.textCrisp; Layout.fillWidth: true; text: qsTr("Keeps the two newest versions of each package (paccache), deletes the rest.")
                                   color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
                        }
                        SetButton { small: true; icon: "trash"; text: qsTr("Clean up…"); enabled: (so.d.cacheBytes || 0) > 0; onClicked: so.s.askCleanCache() }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text { renderType: Theme.textCrisp; text: qsTr("Unneeded packages"); color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold }
                            Text { renderType: Theme.textCrisp; Layout.fillWidth: true
                                   text: so.d.orphansError ? qsTr("Could not be checked.") : (so.d.orphans || []).length ? (so.d.orphans || []).slice(0, 5).join(", ") + ((so.d.orphans || []).length > 5 ? " …" : "") : qsTr("None — everything installed is in use.")
                                   color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
                        }
                        SetButton { small: true; icon: "trash"; text: qsTr("Uninstall…"); enabled: (so.d.orphans || []).length > 0; onClicked: so.s.askOrphans() }
                    }
                }
            }

            AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Automatic updates"); Layout.topMargin: Theme.s4 }
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: auCol.implicitHeight + 2 * Theme.s5
                RoseFace { asWell: true; roseRadius: Theme.rPlate; anchors.fill: parent; radius: Theme.r2; color: Theme.soften(Theme.swaVoid, 0.34); border.width: Theme.hair; border.color: Theme.soften(Theme.swaWashInk, Theme.aWash) }
                ColumnLayout {
                    id: auCol
                    anchors.fill: parent; anchors.margins: Theme.s5
                    spacing: Theme.s2
                    Text {
                        renderType: Theme.textCrisp; Layout.fillWidth: true
                        text: so.au && so.au.unknown ? qsTr("Could not read the timer (systemctl gave no answer).")
                              : !so.au || !so.au.present ? qsTr("Not set up on this computer (nyxus-autoupdate.timer is not installed).")
                              : (so.au.enabled === "enabled" ? qsTr("Daily at %1 (nyxus-autoupdate.timer)").arg(so.s.calTime(so.au)) : qsTr("Switched off"))
                        color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; wrapMode: Text.WordWrap
                    }
                    Text {
                        renderType: Theme.textCrisp; Layout.fillWidth: true
                        visible: so.au && so.au.present
                        text: qsTr("Skips on battery, while a backup or VM runs, or when a guard would break the shell; takes a snapshot; never restarts by itself.")
                        color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap
                    }
                    Repeater {
                        model: so.au && so.au.runs ? so.au.runs.slice(0, 6) : []
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            Rectangle { width: 6; height: 6; radius: 3
                                        color: modelData.kind === "OK" ? (modelData.selfcheck === "failed" ? Theme.swaWarnMi : Theme.swaOkMi) : (modelData.kind === "SKIP" || modelData.kind === "DRY-RUN") ? Theme.swaTextDim : Theme.swaDangerMi }
                            Text { renderType: Theme.textCrisp; Layout.preferredWidth: 84; text: Qt.formatDateTime(new Date(modelData.ts * 1000), "d MMM HH:mm")
                                   color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                            Text { renderType: Theme.textCrisp; Layout.fillWidth: true
                                   textFormat: Text.PlainText
                                   text: (modelData.selfcheck === "failed" ? qsTr("self-check failed · ") : "") + modelData.text.replace(/\s*Self-check FAILED.*$/, "").replace(/ — see .*$/, "").replace(/; undo with.*$/, "")
                                   color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                        }
                    }
                    RowLayout {
                        spacing: Theme.s3
                        Layout.topMargin: Theme.s2
                        SetButton { small: true; ghost: true; icon: "gear"; text: qsTr("Settings ▸ Updates"); onClicked: so.s.openSettingsUpdates() }
                        SetButton { small: true; ghost: true; icon: "refresh"; text: qsTr("Updates"); onClicked: so.s.go("updates") }
                    }
                }
            }
        }
    }
}
