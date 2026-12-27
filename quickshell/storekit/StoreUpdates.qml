// StoreUpdates — what can be updated, and the machine's own update routine.
//   stats: updates, download, disk change, restart needed, last checked
//   the daily nyxus-autoupdate.timer: schedule, next run, last runs and their
//     result (self-check included), a link to Settings ▸ Updates, Undo the
//     last update. The Store works WITH the timer (same nyxus-update path);
//     it never changes its schedule.
//   Arch news since the last full update (manual-intervention items first)
//   groups: System (Arch repos + the [nyxus] channel; update together — Arch
//     has no partial upgrades), AUR, Flatpak (each package on its own)
//   each row opens to its description and release notes
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: up
    property var store: null
    readonly property var s: up.store
    property string openId: ""
    property var notes: ({})
    property bool luOpen: false
    readonly property var lu: up.s && up.s.lastUpdate ? up.s.lastUpdate : ({})
    spacing: Theme.s5

    readonly property var au: up.s ? up.s.autoupdate : ({})
    readonly property var runs: up.au && up.au.runs ? up.au.runs : []
    readonly property var groups: {
        if (!up.s) return [];
        var g = { pacman: [], aur: [], flatpak: [] };
        for (var i = 0; i < up.s.shownUpdates.length; i++) {
            var u = up.s.shownUpdates[i], k = String(u.source || "pacman");
            if (k === "flathub") k = "flatpak";
            (g[k] = g[k] || []).push(u);
        }
        var out = [];
        if (g.pacman.length) out.push({ id: "pacman", label: qsTr("System"), note: qsTr("Arch repositories and the Nyxus channel. These update together: Arch does not support updating one package alone."), rows: g.pacman });
        if (g.aur.length) out.push({ id: "aur", label: qsTr("AUR"), note: qsTr("Rebuilt from their recipes, one by one or all together."), rows: g.aur });
        if (g.flatpak.length) out.push({ id: "flatpak", label: qsTr("Flathub"), note: qsTr("Sandboxed apps; each can update on its own."), rows: g.flatpak });
        return out;
    }
    readonly property var flat: {
        var out = [];
        for (var i = 0; i < up.groups.length; i++) {
            out.push({ kind: "group", g: up.groups[i] });
            for (var j = 0; j < up.groups[i].rows.length; j++) out.push({ kind: "row", u: up.groups[i].rows[j], gid: up.groups[i].id });
        }
        return out;
    }
    readonly property real diskDelta: {
        var d = 0;
        for (var i = 0; i < (up.s ? up.s.shownUpdates.length : 0); i++) {
            var u = up.s.shownUpdates[i];
            if (u.instSize && u.oldSize) d += Number(u.instSize) - Number(u.oldSize);
        }
        return d;
    }
    readonly property var newsSince: {
        if (!up.s) return [];
        var out = [];
        for (var i = 0; i < up.s.news.length; i++)
            if (up.s.lastFullUpgrade > 0 && up.s.news[i].ts > up.s.lastFullUpgrade) out.push(up.s.news[i]);
        return out;
    }
    function toggle(u) {
        up.openId = up.openId === u.id ? "" : u.id;
        if (up.openId.length && up.notes[u.id] === undefined) {
            var m = Object.assign({}, up.notes); m[u.id] = null; up.notes = m;
            up.s.runJson(["changelog", u.source === "flatpak" ? "flatpak" : u.source, u.id], function (j) {
                if (!up) return;
                var n = Object.assign({}, up.notes); n[u.id] = j || {}; up.notes = n;
            });
        }
    }
    function runLine(r) {
        if (!r) return "";
        var k = r.kind === "OK" ? (r.selfcheck === "failed" ? qsTr("Updated — self-check failed") : qsTr("Updated")) : r.kind === "SKIP" ? qsTr("Skipped")
              : r.kind === "DRY-RUN" ? qsTr("Test run") : r.kind === "NONE" ? qsTr("Up to date") : r.kind === "FAIL" ? qsTr("Failed")
              : r.kind === "WARN" ? qsTr("Warning") : r.kind === "NOTE" ? qsTr("Note") : r.kind;
        return k + ": " + r.text.replace(/\s*Self-check FAILED.*$/, "").replace(/ — see .*$/, "").replace(/; undo with.*$/, "");
    }

    AppStats {
        Layout.fillWidth: true
        model: up.s ? [
            { label: qsTr("Updates"), value: up.s.updChecking ? "…" : String(up.s.shownUpdates.length), lit: up.s.shownUpdates.length > 0 },
            { label: qsTr("Download"), value: up.s.fmtBytes(up.s.updDownload) || "0 B" },
            { label: qsTr("Disk"), value: (up.diskDelta >= 0 ? "+" : "−") + (up.s.fmtBytes(Math.abs(up.diskDelta)) || "0 B") },
            { label: qsTr("Restart"), value: String(up.s.updRestart), level: up.s.updRestart > 0 ? 1 : 0 },
            { label: qsTr("Checked"), value: up.s.fmtAgo(up.s.updChecked) },
            { label: qsTr("Full update"), value: up.s.lastFullUpgrade ? up.s.fmtAgo(up.s.lastFullUpgrade) : "" }
        ] : []
    }

    // the routine: timer + actions
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: auCol.implicitHeight + 2 * Theme.s5
        RoseFace { asWell: true; roseRadius: Theme.rPlate; anchors.fill: parent; radius: Theme.r2; color: Theme.soften(Theme.swaVoid, 0.34); border.width: Theme.hair; border.color: Theme.soften(Theme.swaWashInk, Theme.aWash) }
        RowLayout {
            id: auCol
            anchors.fill: parent
            anchors.margins: Theme.s5
            spacing: Theme.s6
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                RowLayout {
                    spacing: Theme.s3
                    SetGlyph { mx: Theme.mx; name: "clock"; size: 14; color: up.au && up.au.enabled === "enabled" ? Theme.swaAccInk : Theme.swaTextDim }
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: up.au && up.au.unknown ? qsTr("Could not read the automatic-update timer (systemctl gave no answer).")
                              : !up.au || !up.au.ok && !up.au.present ? qsTr("Reading the automatic-update timer…")
                              : !up.au.present ? qsTr("This computer has no automatic updates (nyxus-autoupdate.timer is not installed).")
                              : up.au.enabled === "enabled"
                                ? qsTr("Automatic updates every day at %1 · next run %2").arg(up.s.calTime(up.au)).arg(up.au.next ? up.s.fmtIn(up.au.next) : "")
                                : qsTr("Automatic updates are switched off.")
                        color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
                    }
                    StoreChip { visible: up.au && up.au.running === true; text: qsTr("Running now"); tone: Theme.swaWeave; strong: true }
                }
                Repeater {
                    model: up.runs.slice(0, 3)
                    delegate: RowLayout {
                        required property var modelData
                        spacing: Theme.s4
                        Layout.fillWidth: true
                        Text { renderType: Theme.textCrisp; Layout.preferredWidth: 120; textFormat: Text.PlainText; text: up.s.fmtWhen(modelData.ts)
                               color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
                        Text {
                            renderType: Theme.textCrisp; Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: up.runLine(modelData)
                            color: modelData.selfcheck === "failed" || modelData.kind === "FAIL" ? Theme.swaWarnMi : Theme.swaTextMuted
                            font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight
                        }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: up.runs.length > 0 && up.runs[0].selfcheck === "failed"
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: qsTr("The self-check after the last automatic update reported a problem. Its full report is in %1.").arg(up.au.log || "/var/log/nyxus-autoupdate.log")
                    color: Theme.swaWarnMi; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap
                }
            }
            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                spacing: Theme.s3
                RowLayout {
                    spacing: Theme.s3
                    Layout.alignment: Qt.AlignRight
                    SetButton { small: true; ghost: true; icon: "refresh"; text: up.s && up.s.updChecking ? qsTr("Checking…") : qsTr("Check now")
                                busy: up.s && up.s.updChecking; onClicked: up.s.loadUpdates(true) }
                    SetButton { small: true; primary: true; icon: "dl"; visible: up.s && up.s.shownUpdates.length > 0
                                text: qsTr("Update all") + (up.s && up.s.updDownload > 0 ? " · " + up.s.fmtBytes(up.s.updDownload) : "")
                                enabled: up.s && !(up.s.txCur && up.s.txCur.action === "upgrade"); onClicked: up.s.askUpdateGroup("all") }
                }
                RowLayout {
                    spacing: Theme.s3
                    Layout.alignment: Qt.AlignRight
                    SetButton { small: true; ghost: true; icon: "gear"; text: qsTr("Schedule…"); onClicked: up.s.openSettingsUpdates() }
                }
            }
        }
    }

    // Q-021 — the LAST update, and the one-click way back. Read from
    // pacman.log (no password to look): when, what changed (from → to), the
    // snapshot pair snap-pac took around it. "Undo this update…" asks once,
    // showing exactly this, then reverts through nyxus-update --rollback.
    Item {
        id: luCard
        Layout.fillWidth: true
        visible: up.lu && up.lu.ok !== undefined
        Layout.preferredHeight: luCol.implicitHeight + 2 * Theme.s5
        RoseFace { asWell: true; roseRadius: Theme.rPlate; edgeInk: up.lu.found && up.lu.status !== "completed" ? Theme.soften(Theme.swaWarnMi, 0.5) : "transparent"; anchors.fill: parent; radius: Theme.r2; color: Theme.soften(Theme.swaVoid, 0.34); border.width: Theme.hair
                     border.color: up.lu.found && up.lu.status !== "completed" ? Theme.soften(Theme.swaWarnMi, 0.5) : Theme.soften(Theme.swaWashInk, Theme.aWash) }
        ColumnLayout {
            id: luCol
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            anchors.margins: Theme.s5
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                SetGlyph { mx: Theme.mx; name: "refresh"; size: 14; color: up.lu.found ? Theme.swaWeave : Theme.swaTextDim; Layout.alignment: Qt.AlignTop }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s1
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: up.lu.ok === false ? qsTr("Could not read the update history")
                            : !up.lu.found ? qsTr("No system update in the history yet")
                            : qsTr("Last update · %1").arg(up.s.fmtWhen(up.lu.ts))
                        color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: up.lu.ok === false ? String(up.lu.error || "")
                            : !up.lu.found ? qsTr("When an update runs, it shows here with what it changed and a way to undo it.")
                            : [qsTr("%1 packages changed").arg(up.lu.count),
                               up.lu.pair ? qsTr("snapshots %1 → %2").arg(up.lu.pre).arg(up.lu.post) : qsTr("no snapshot pair recorded"),
                               up.lu.kernel ? qsTr("kernel or driver included") : "",
                               up.lu.status !== "completed" ? qsTr("did not finish") : ""].filter(function (x) { return x.length; }).join("  ·  ")
                        color: up.lu.found && up.lu.status !== "completed" ? Theme.swaWarnMi : Theme.swaTextMuted
                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap
                    }
                }
                SetButton { small: true; ghost: true; icon: up.luOpen ? "chevd" : "list"; visible: !!up.lu.found
                            text: up.luOpen ? qsTr("Hide changes") : qsTr("What changed"); onClicked: up.luOpen = !up.luOpen }
                // Undo only when what is shown is exactly what would be undone (Q-021 D5);
                // otherwise the way back is Recovery, and the card says why
                SetButton { small: true; icon: "clock"; visible: !!up.lu.found && up.lu.undo === "ok"; text: qsTr("Undo this update…")
                            enabled: up.s && !(up.s.txCur && up.s.txCur.action === "rollback"); onClicked: up.s.askRollback() }
                SetButton { small: true; ghost: true; icon: "history"; visible: !!up.lu.found && up.lu.undo !== "ok"; text: qsTr("Open Recovery")
                            onClicked: up.s.openRecovery() }
            }
            // why there is no Undo for this one (Q-021 D5): said in full, under the row
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                Layout.leftMargin: 14 + Theme.s5
                visible: !!up.lu.found && !!up.lu.undo && up.lu.undo !== "ok"
                textFormat: Text.PlainText
                text: visible && up.s ? up.s.noUndoReason(up.lu) : ""
                color: Theme.swaTextMuted
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap
            }
            Flow {
                Layout.fillWidth: true
                Layout.leftMargin: 14 + Theme.s5
                visible: up.luOpen && !!up.lu.found
                spacing: Theme.s2
                Repeater {
                    model: up.luOpen && up.s ? up.s.updateLines(up.lu, 60) : []
                    delegate: Text {
                        required property var modelData
                        renderType: Theme.textCrisp
                        width: Math.min(implicitWidth, Math.floor(luCol.width / 2) - Theme.s6)
                        textFormat: Text.PlainText
                        text: modelData
                        color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        rightPadding: Theme.s6
                    }
                }
            }
        }
    }

    // Arch news since the last full update — read BEFORE updating
    Repeater {
        model: up.newsSince.slice(0, 2)
        delegate: Item {
            required property var modelData
            Layout.fillWidth: true
            Layout.preferredHeight: 44
            SmoothRect { property color swaInk: Theme.swaFill(Theme.swaWarnMi, 0.10); SwaPool {} anchors.fill: parent; radius: Theme.r2; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWarnMi, 0.10); border.width: Theme.hair; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWarnMi, 0.5) }
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                spacing: Theme.s4
                SetGlyph { mx: Theme.mx; name: "warn"; size: 14; color: Theme.swaWarnMi }
                Text { renderType: Theme.textCrisp; text: qsTr("Arch news since your last update:"); color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; textFormat: Text.PlainText; text: modelData.title; color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; elide: Text.ElideRight }
                SetButton { small: true; ghost: true; text: qsTr("Read"); onClicked: up.s.openUrl(modelData.link) }
            }
        }
    }

    ListView {
        id: lv
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: up.flat
        spacing: Theme.s1
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        currentIndex: -1
        ScrollRail { flick: lv }
        Keys.onDownPressed: { var i = lv.currentIndex; do { i++; } while (i < up.flat.length && up.flat[i].kind !== "row"); if (i < up.flat.length) lv.currentIndex = i; }
        Keys.onUpPressed: { var i = lv.currentIndex; do { i--; } while (i >= 0 && up.flat[i].kind !== "row"); if (i >= 0) lv.currentIndex = i; }
        Keys.onReturnPressed: if (lv.currentIndex >= 0) up.toggle(up.flat[lv.currentIndex].u)
        Keys.onSpacePressed: if (lv.currentIndex >= 0) up.toggle(up.flat[lv.currentIndex].u)
        Keys.onMenuPressed: if (lv.currentIndex >= 0) up.s.appMenu(up.flat[lv.currentIndex].u, "updates")

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property var s: up.s
            readonly property bool isG: row.modelData.kind === "group"
            readonly property var u: row.modelData.u
            readonly property bool open_: !row.isG && up.openId === row.u.id
            readonly property var nt: !row.isG ? up.notes[row.u.id] : null
            readonly property bool cur: lv.currentIndex === row.index && lv.activeFocus
            width: lv.width - Theme.s5
            height: row.isG ? 58 : (row.open_ ? 50 + detCol.implicitHeight + Theme.s5 : 50)

            // group header
            RowLayout {
                visible: row.isG
                anchors.fill: parent
                anchors.leftMargin: Theme.s3
                anchors.topMargin: Theme.s4
                spacing: Theme.s4
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    RowLayout {
                        spacing: Theme.s3
                        AppCap { label: row.isG ? row.modelData.g.label : "" }
                        // how many, how much, and who vouches for them
                        StoreHome.FigurePill { icon: "refresh"; ink: Theme.swaAccInk; text: row.isG ? String(row.modelData.g.rows.length) : ""
                                               tip: row.isG ? row.s.fmtCount(row.modelData.g.rows.length, qsTr("1 update ready"), qsTr("%1 updates ready")) : "" }
                        StoreHome.FigurePill { icon: "dl"; ink: Theme.swaAccInk; text: row.isG ? row.s.fmtBytes(row.s.sizeOf(row.modelData.g.rows)) : ""
                                               tip: text.length ? qsTr("%1 to download").arg(text) : "" }
                        Repeater {
                            model: row.isG ? row.s.trustIn(row.modelData.g.rows) : []
                            delegate: StoreHome.TrustBadge { required property var modelData; trust: modelData }
                        }
                    }
                    Text { renderType: Theme.textCrisp; Layout.fillWidth: true; textFormat: Text.PlainText; text: row.isG ? row.modelData.g.note : ""
                           color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                }
                SetButton {
                    visible: row.isG && up.groups.length > 1
                    small: true; ghost: true; icon: "dl"
                    text: row.isG ? (row.modelData.g.id === "pacman" ? qsTr("Update system") : qsTr("Update these")) : ""
                    onClicked: up.s.askUpdateGroup(row.modelData.g.id)
                }
            }

            // one update
            Item {
                visible: !row.isG
                anchors.fill: parent
                RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    roseRadius: Theme.rPlate; pressed: rfTap1.pressed; hot: rh.hovered || row.cur || row.open_; litHover: row.cur ? 0.4 : 0.18; rimRest: 0.28
                    anchors.fill: parent; radius: Theme.r2
                    color: row.cur ? Theme.soften(Theme.swaAccFill, 0.14) : Theme.soften(Theme.swaVoid, rh.hovered || row.open_ ? 0.44 : 0.24)
                    border.width: Theme.hair
                    border.color: row.cur || row.open_ ? Theme.soften(Theme.swaSeamInk, 0.8) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                }
                HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: rh.hovered && !row.cur }
                RowLayout {
                    id: head
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    height: 50
                    anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                    spacing: Theme.s5
                    SetGlyph { mx: Theme.mx; name: row.open_ ? "chevd" : "chev"; size: 12; color: Theme.swaTextDim }
                    StoreIcon { size: 30; path: row.isG ? "" : (row.u.icon || up.s.iconOf(row.u)); glyph: row.isG ? "box" : (row.u.source === "flatpak" ? "layers" : "box") }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.minimumWidth: 0
                        spacing: 0
                        RowLayout {
                            spacing: Theme.s3
                            Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: row.isG ? "" : (row.u.label || row.u.name)
                                   color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.maximumWidth: 240 }
                            Text { renderType: Theme.textCrisp; visible: !row.isG && !!row.u.label && row.u.label !== row.u.name; textFormat: Text.PlainText; text: row.isG ? "" : row.u.name
                                   color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; Layout.maximumWidth: 200 }
                            StoreChip { visible: !row.isG && row.u.restart === true; text: qsTr("Restart"); tone: Theme.swaWeave }
                            StoreChip { visible: !row.isG && row.u.nyxus === true; text: qsTr("Nyxus"); tone: Theme.swaPlum }
                        }
                        Text { renderType: Theme.textCrisp; Layout.fillWidth: true; textFormat: Text.PlainText; text: row.isG ? "" : (row.u.desc || "")
                               color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: row.isG ? "" : ((row.u.from || "?") + "  →  " + (row.u.to || "?"))
                        color: Theme.swaTextMuted; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        Layout.preferredWidth: 230; horizontalAlignment: Text.AlignRight; elide: Text.ElideMiddle
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.preferredWidth: 60; horizontalAlignment: Text.AlignRight
                        textFormat: Text.PlainText
                        text: row.isG ? "" : row.s.fmtBytes(row.u.dlSize)
                        color: Theme.swaText; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                    }
                    StoreHome.TrustBadge { mark: true; trust: row.isG ? null : row.s.trustOf(row.u) }
                    Item {
                        Layout.preferredWidth: 96
                        Layout.preferredHeight: 20
                        StoreChip { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    text: row.isG ? "" : up.s.srcLabel(row.u); tone: row.isG ? Theme.swaAccInk : up.s.srcColor(row.u) }
                    }
                    SetButton {
                        visible: !row.isG && up.s.jobState(row.u) === ""
                        small: true; icon: "refresh"; text: qsTr("Update")
                        onClicked: up.s.request(row.u, "update", row.u.source)
                    }
                    SetButton {
                        visible: !row.isG && up.s.jobState(row.u) !== ""
                        small: true; busy: up.s.jobState(row.u) === "working"; ghost: true
                        text: up.s.jobState(row.u) === "queued" ? qsTr("Queued") : qsTr("Updating…")
                    }
                }
                ColumnLayout {
                    id: detCol
                    visible: row.open_
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: head.bottom
                    anchors.leftMargin: Theme.s10 + Theme.s5; anchors.rightMargin: Theme.s6
                    spacing: Theme.s2
                    Text {
                        renderType: Theme.textCrisp; Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: row.isG ? "" : [row.u.instSize ? qsTr("%1 on disk after the update").arg(up.s.fmtBytes(row.u.instSize)) : "",
                                              row.u.oldSize ? qsTr("(%1 now)").arg(up.s.fmtBytes(row.u.oldSize)) : "",
                                              row.u.repo ? qsTr("from %1").arg(row.u.repo) : ""].filter(function (x) { return x; }).join("  ")
                        color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                    }
                    Text {
                        renderType: Theme.textCrisp; Layout.fillWidth: true
                        visible: row.nt === null
                        text: qsTr("Reading release notes…")
                        color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    }
                    Repeater {
                        model: row.nt && row.nt.releases ? row.nt.releases.slice(0, 2) : []
                        delegate: Text {
                            required property var modelData
                            renderType: Theme.textCrisp; Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: qsTr("Version %1").arg(modelData.version) + (modelData.notes.length ? ":  " + modelData.notes.slice(0, 4).join("  ") : "")
                            color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap; maximumLineCount: 4; elide: Text.ElideRight
                        }
                    }
                    Repeater {
                        model: row.nt && row.nt.commits ? row.nt.commits.slice(0, 3) : []
                        delegate: Text {
                            required property var modelData
                            renderType: Theme.textCrisp; Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: String(modelData.date || "").substring(0, 10) + "  " + (modelData.subject || "")
                            color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        Repeater {
                            model: row.nt && row.nt.links ? row.nt.links : []
                            delegate: SetButton {
                                required property var modelData
                                small: true; ghost: true; icon: "globe"; text: modelData.label
                                onClicked: up.s.openUrl(modelData.url)
                            }
                        }
                    }
                }
                HoverHandler { id: rh; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: rfTap1; onTapped: { lv.forceActiveFocus(); lv.currentIndex = row.index; up.toggle(row.u); } }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { lv.currentIndex = row.index; up.s.appMenu(row.u, "updates"); } }
            }
        }

        // all clear
        ColumnLayout {
            anchors.centerIn: parent
            visible: up.flat.length === 0
            spacing: Theme.s4
            SetGlyph { plain: Theme.mxBleed; mx: Theme.mx; Layout.alignment: Qt.AlignHCenter; name: up.s && up.s.updChecking ? "refresh" : (up.s && up.s.updError ? "warn" : "check"); size: 32; color: up.s && up.s.updChecking ? Theme.swaAccInk : (up.s && up.s.updError ? Theme.swaWarnMi : Theme.swaOkMi) }
            Text {
                renderType: Theme.textCrisp
                Layout.alignment: Qt.AlignHCenter
                textFormat: Text.PlainText
                text: up.s && up.s.updChecking ? qsTr("Checking every source for updates…")
                      : up.s && up.s.updError ? qsTr("Couldn't check for updates — %1").arg(up.s.updError) : qsTr("Everything is up to date")
                wrapMode: Text.WordWrap; Layout.maximumWidth: 520; horizontalAlignment: Text.AlignHCenter
                color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
            }
            Text {
                renderType: Theme.textCrisp
                Layout.alignment: Qt.AlignHCenter
                textFormat: Text.PlainText
                text: up.s ? (up.s.updError ? qsTr("Press Check again to retry. Last good check: %1").arg(up.s.updChecked ? up.s.fmtAgo(up.s.updChecked) : qsTr("never")) : qsTr("Checked %1").arg(up.s.fmtAgo(up.s.updChecked))) : ""
                color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            }
        }
    }
}
