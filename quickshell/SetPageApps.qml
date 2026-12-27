pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Apps & defaults.   MODULE 6.
//
// Backend: `xdg-mime query default` / `xdg-mime default`. Same handlers
// the same handlers the desktop already uses. This is the glass surface
// for the handful a person actually changes (browser, photos, mail,
// files). It is not the installed-package dump — that dump is what made
// first-open feel like too much. Uninstall stays in the package manager.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Apps & defaults")
    blurb: qsTr("Which app opens web pages, photos, mail, files and the terminal.")

    property var everyday: []
    property var media: []
    property var documents: []
    property bool probed: false
    // batch 5: a list that could not be READ (probeFailed) is not a change that went wrong
    // (lastFailed). Both used `lastFailed`, so opening the page on a machine where the helper
    // failed showed "Something went wrong updating a default." though nothing had been changed.
    property bool probeFailed: false
    property bool lastFailed: false

    readonly property var everydayIds: ["browser", "mail", "files", "terminal"]
    readonly property var mediaIds: ["photos", "video", "music"]
    readonly property var documentIds: ["pdf", "text"]

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        probe.running = true;
    }

    Component.onCompleted: probe.running = true

    // ── TRK-4300 · a role is a FAMILY of types, not one ─────────────────
    // Until 2026-11-20 each role set exactly one MIME type (Photos =
    // image/jpeg), so a PNG still opened in whatever had it before. The
    // probe and the write now live in settings-io.py next to this file:
    // `defaults-list` reports the handler of the role's primary type
    // (`xdg-mime query default`) plus how many of that app's family types
    // it already owns in mimeapps.list; `defaults-set ROLE APP` runs ONE
    // `xdg-mime default APP t1 t2 …` over every type the app declares in
    // the family (image/* for Photos, text/* minus text/html for Plain
    // text, …), then queries each type back and reports how many took.
    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))
    property string lastNote: ""
    property string probeNote: ""

    Process {
        id: probe
        running: false
        command: ["python3", page.io, "defaults-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v;
                try {
                    v = JSON.parse(String(this.text));
                } catch (e) {
                    page.probeFailed = true;
                    page.probed = true;
                    return;
                }
                if (!v.ok) {
                    page.probeFailed = true;
                    page.probeNote = String(v.error || "");
                    page.probed = true;
                    return;
                }
                page.probeFailed = false;
                page.probeNote = "";
                var rows = v.roles || [];
                var ev = [], me = [], doc = [];
                for (var i = 0; i < rows.length; ++i) {
                    var r = rows[i];
                    if (page.everydayIds.indexOf(r.id) >= 0)
                        ev.push(r);
                    else if (page.mediaIds.indexOf(r.id) >= 0)
                        me.push(r);
                    else
                        doc.push(r);
                }
                page.everyday = ev;
                page.media = me;
                page.documents = doc;
                page.probed = true;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    page.probeFailed = true;
            }
        }
    }

    Process {
        id: setter
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v) {
                    page.lastFailed = true;
                    page.lastNote = "";
                    return;
                }
                page.lastFailed = !v.ok;
                page.lastNote = v.ok
                    ? (v.role === "terminal" ? qsTr("%1 is now the default terminal.").arg(String(v.label))
                       : v.total === 1 ? qsTr("%1 now opens this type.").arg(String(v.label))
                                     : qsTr("%1 now opens all %2 types it supports here.")
                                           .arg(String(v.label)).arg(v.total))
                    : qsTr("Only %1 of %2 types changed: %3").arg(v.verified || 0)
                          .arg(v.total || 0).arg(String(v.error || ""));
            }
        }
        onRunningChanged: {
            if (!setter.running)
                probe.running = true;
        }
    }

    // Instrument figures, all read from the probe above.
    readonly property var allRoles: page.everyday.concat(page.media, page.documents)
    readonly property int rolesSet: {
        var n = 0;
        for (var i = 0; i < page.allRoles.length; ++i)
            if (page.allRoles[i].current && page.allRoles[i].current !== "")
                ++n;
        return n;
    }
    readonly property int rolesPartial: {
        var n = 0;
        for (var i = 0; i < page.allRoles.length; ++i) {
            var r = page.allRoles[i];
            if (r.current && r.current !== "" && r.total > 1 && r.covered < r.total)
                ++n;
        }
        return n;
    }
    function roleName(id) {
        for (var i = 0; i < page.allRoles.length; ++i) {
            var r = page.allRoles[i];
            if (r.id === id)
                return !r.current || r.current === "" ? "\u2014"
                    : (r.currentLabel && r.currentLabel !== "" ? String(r.currentLabel) : String(r.current).replace(".desktop", ""));
        }
        return "\u2014";
    }

    function setDefault(roleId, desktop) {
        if (setter.running || !desktop || !roleId)
            return;
        page.lastFailed = false;
        page.lastNote = "";
        setter.command = ["python3", page.io, "defaults-set", String(roleId), String(desktop)];
        setter.running = true;
    }

    // "Viewer · 9 of 9 image types" — who opens the role now, and how much of
    // the role it actually owns. A partial count is the cue to pick it again.
    function roleSub(r) {
        if (!r.current || r.current === "")
            return qsTr("No default set");
        var name = r.currentLabel !== "" ? r.currentLabel : r.current.replace(".desktop", "");
        if (r.total > 1)
            return qsTr("Opens with %1 · %2 of %3 types it supports").arg(name).arg(r.covered).arg(r.total);
        return qsTr("Opens with %1").arg(name);
    }

    ownStage: true

    // ══ THE PATCH BAY (T-0144): what the page opens on ═══════════════════════════════════════════
    // Every kind of thing this page sets a default for, in a row along a rail, each wired down to the app that opens
    // it: the app's own icon and name, and the app's OWN COLOUR (read from its icon) in the node, the wire and a soft
    // light in the glass under it, so Chromium is Chromium at a glance. A full node: the app opens every type of that
    // kind it can. A ring: it opens only some of them (pick it again below). No wire and an empty socket: nothing
    // opens that kind. The marks are as large as the four the page opened on in 1.0.
    // A socket is a button: it takes you to the row where that default is chosen. All of it is the read this page
    // already makes (`allRoles`), so while that read is out, or failed, the bay is not drawn and the words say why.
    function appFor(desktop) {
        const want = String(desktop || "").replace(/\.desktop$/, "");
        if (want === "")
            return null;
        for (let k = 0; k < page.installed.length; k++)
            if (String(page.installed[k].id) === want)
                return page.installed[k];
        return null;
    }
    function cardFor(roleId) {
        return page.everydayIds.indexOf(roleId) >= 0 ? everydayCard : page.mediaIds.indexOf(roleId) >= 0 ? mediaCard : documentsCard;
    }
    readonly property bool bayKnown: page.probed && !page.probeFailed && page.allRoles.length > 0
    readonly property int rolesOpen: page.allRoles.length - page.rolesSet
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Apps & defaults")
            tone: !page.probed ? "dim" : page.probeFailed || page.lastFailed ? "bad" : page.rolesOpen > 0 ? "warn" : "ok"
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s8
                SetHero.Words {
                    Layout.alignment: Qt.AlignVCenter
                    tone: stage.tone
                    title: qsTr("%1 apps").arg(page.installed.length)
                    sub: !page.probed ? qsTr("Reading what opens what…") : page.probeFailed ? qsTr("The list of default apps could not be read; everything still opens as it did") : qsTr("Installed on this computer, and what opens each kind of file")
                }
                SetHero.Figure {
                    visible: page.bayKnown
                    Layout.alignment: Qt.AlignVCenter
                    px: Theme.typePx(44)
                    value: page.rolesSet + "/" + page.allRoles.length
                    caption: qsTr("Default apps")
                    hot: page.rolesOpen > 0
                }
            }
            // the bay
            Item {
                id: bay
                visible: page.bayKnown
                Layout.fillWidth: true
                readonly property int perRow: stage.width >= 560 ? Math.max(1, page.allRoles.length) : Math.max(1, Math.ceil(page.allRoles.length / 2))
                readonly property int cell: Math.floor(bay.width / bay.perRow)
                readonly property int cellH: 140
                implicitHeight: Math.ceil(page.allRoles.length / bay.perRow) * bay.cellH
                Repeater {
                    model: page.allRoles
                    delegate: Item {
                        id: socket
                        required property var modelData
                        required property int index
                        readonly property bool set_: !!socket.modelData.current && socket.modelData.current !== ""
                        readonly property bool partial: socket.set_ && socket.modelData.total > 1 && socket.modelData.covered < socket.modelData.total
                        readonly property var app: page.appFor(socket.modelData.current)
                        readonly property string appName: !socket.set_ ? "" : socket.modelData.currentLabel && socket.modelData.currentLabel !== ""
                                                          ? String(socket.modelData.currentLabel) : String(socket.modelData.current).replace(/\.desktop$/, "")
                        readonly property bool lit: socketHov.hovered || socket.activeFocus
                        x: (socket.index % bay.perRow) * bay.cell
                        y: Math.floor(socket.index / bay.perRow) * bay.cellH
                        width: bay.cell
                        height: bay.cellH
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: String(socket.modelData.title) + ": " + page.roleSub(socket.modelData)
                        Accessible.focusable: true
                        Accessible.onPressAction: page.reveal(page.cardFor(socket.modelData.id))
                        Keys.onPressed: function (ev) {
                            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { page.reveal(page.cardFor(socket.modelData.id)); ev.accepted = true; }
                        }
                        HoverHandler { id: socketHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: page.reveal(page.cardFor(socket.modelData.id)) }
                        // the rail the kinds hang from: one run per socket, so it reads as one line across the bay
                        Rectangle { y: Theme.s7; width: parent.width; height: 1; color: Theme.soften(Theme.swaPlumLit, 0.26) }
                        SetHero.Tag {
                            width: parent.width - Theme.s2
                            anchors.horizontalCenter: parent.horizontalCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: String(socket.modelData.title)
                            on: socket.lit
                            ink: socket.lit ? Theme.swText : Theme.swLabel
                        }
                        // the app's own colour, read from its icon
                        SetHero.Own { id: hue; source: socket.set_ && socket.app ? LookIcons.path(String(socket.app.icon || "")) : "" }
                        // its soft light in the glass, under the socket
                        SetHero.Light {
                            visible: socket.set_ && hue.known
                            anchors.centerIn: seat
                            width: Math.min(socket.width + Theme.s8, 148); height: 132
                            tone: hue.tint
                            strength: socket.lit ? 2.0 : 1.6
                        }
                        // the node on the rail, and the wire down to the app
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: Theme.s7 - 4
                            width: 9; height: 9; radius: 4.5
                            color: Theme.soften(hue.tint, socket.set_ && !socket.partial ? 1 : 0)
                            border.width: socket.partial ? 2 : 1
                            border.color: socket.set_ ? hue.tint : Theme.soften(Theme.swaPlumLit, 0.6)
                        }
                        Rectangle {
                            visible: socket.set_
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: Theme.s7 + 5
                            width: 1; height: Theme.s6 - 1
                            color: Theme.soften(hue.tint, socket.lit ? 1 : 0.7)
                            Behavior on color { ColorAnimation { duration: Theme.durHover } }
                        }
                        // the app in its socket
                        Item {
                            id: seat
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: Theme.s7 + 4 + Theme.s6 + Theme.s1
                            width: Theme.s10 + Theme.s6; height: width
                            scale: socket.lit ? 1.05 : 1
                            Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.r1 + Theme.s2
                                color: socket.set_ && hue.known ? Theme.soften(hue.tint, socket.lit ? 0.20 : 0.11) : Theme.soften(Theme.swaPlumFill, socket.set_ ? (socket.lit ? 0.22 : 0.10) : 0)
                                border.width: 1
                                border.color: socket.set_ && hue.known ? Theme.soften(hue.tint, socket.lit ? 0.8 : 0.42) : Theme.soften(Theme.swaPlumLit, socket.lit ? 0.7 : socket.set_ ? 0.32 : 0.26)
                                Behavior on color { ColorAnimation { duration: Theme.durHover } }
                                Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
                            }
                            SetAppIcon {
                                visible: socket.set_
                                anchors.centerIn: parent
                                size: 44
                                icon: socket.app ? String(socket.app.icon || "") : ""
                                name: socket.appName
                            }
                        }
                        Text {
                            anchors.top: seat.bottom
                            anchors.topMargin: Theme.s3
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width - Theme.s3
                            horizontalAlignment: Text.AlignHCenter
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText       // an app's name is an outside string
                            text: socket.set_ ? socket.appName : qsTr("No default set")
                            color: socket.set_ ? Theme.swBody : Theme.swHint
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                        FocusRing { anchors.fill: parent; anchors.margins: Theme.s1; active: socket.activeFocus; radius: Theme.r1 }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                Flow {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s4
                    SetButton { text: qsTr("Find & install apps"); icon: "search"; onClicked: Bus.openSettings("store-search") }
                    SetButton { text: qsTr("Startup apps"); icon: "rocket"; onClicked: Bus.openSettings("startup") }
                    SetButton { text: qsTr("Open the Store"); icon: "apps"; onClicked: Bus.openStore() }
                }
                SetHero.Pill {
                    visible: page.bayKnown && (page.rolesOpen > 0 || page.rolesPartial > 0)
                    Layout.alignment: Qt.AlignVCenter
                    tone: "warn"
                    value: page.rolesOpen > 0 ? (page.rolesOpen === 1 ? qsTr("1 kind has no app") : qsTr("%1 kinds have no app").arg(page.rolesOpen))
                                              : qsTr("%1 only open some types").arg(page.rolesPartial)
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Defaults")
        // the chip says what is wrong (batch 5: an amber "Check" that did not say what to check)
        status: !page.probed ? qsTr("Reading")
                : page.probeFailed ? qsTr("Unreadable")
                : page.lastFailed ? qsTr("Change failed")
                : (page.rolesPartial > 0 ? qsTr("%1 partial").arg(page.rolesPartial) : qsTr("Set"))
        level: !page.probed ? -1 : ((page.probeFailed || page.lastFailed || page.rolesPartial > 0) ? 1 : 0)
        live: qsTr("default apps")
        readouts: [
            { label: qsTr("Roles"), value: page.probed ? String(page.allRoles.length) : "—" },
            { label: qsTr("Set"), value: page.probed ? String(page.rolesSet) : "—", level: page.probed && page.rolesSet < page.allRoles.length ? 1 : 0 },
            { label: qsTr("Browser"), value: page.roleName("browser") },
            { label: qsTr("Files"), value: page.roleName("files") }
        ]
    }
    // every app with a place in Start (the same list Start reads), A to Z
    readonly property var installed: {
        var a = DesktopEntries.applications ? DesktopEntries.applications.values : [], out = [];
        for (var i = 0; i < a.length; i++) if (a[i] && !a[i].noDisplay && String(a[i].name || "") !== "") out.push(a[i]);
        return out.sort(function (x, y) { return String(x.name).localeCompare(String(y.name)); });
    }
    property string appQuery: ""
    property bool appAll: false
    readonly property var appHits: {
        var q = page.appQuery.trim().toLowerCase();
        return q === "" ? page.installed : page.installed.filter(function (a) { return (String(a.name) + " " + String(a.genericName || "") + " " + String(a.comment || "")).toLowerCase().indexOf(q) >= 0; });
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetCard {
            heading: qsTr("Installed apps")
            summary: page.appQuery !== "" ? qsTr("%1 found").arg(page.appHits.length) : ""
            SetRow { icon: "search"; title: qsTr("Find an app"); sub: qsTr("By name, or by what it does")
                SetField { width: 240; placeholder: qsTr("Search %1 apps").arg(page.installed.length); onTextChanged: page.appQuery = text } }
            Repeater {
                model: page.appAll || page.appQuery !== "" ? page.appHits.slice(0, 60) : page.appHits.slice(0, 8)
                delegate: SetRow {
                    id: ar
                    required property var modelData
                    title: String(ar.modelData.name)
                    sub: String(ar.modelData.comment || ar.modelData.genericName || "")
                    lead: SetAppIcon { anchors.centerIn: parent; size: 32; icon: String(ar.modelData.icon || ""); name: String(ar.modelData.name) }
                    menuRows: [{ label: qsTr("Open the app"), action: function () { ar.modelData.execute(); } }, { label: qsTr("Search the Store"), action: function () { Bus.openSettings("store-search"); } }]
                    SetButton { text: qsTr("Open"); onClicked: ar.modelData.execute() }
                }
            }
            SetRow { available: page.appHits.length === 0; icon: "search"; title: qsTr("No app called that"); sub: qsTr("It may still be in the Store"); navigates: true; onActivated: Bus.openSettings("store-search") }
            SetRow { available: page.appQuery === "" && page.installed.length > 8; icon: "list"; title: page.appAll ? qsTr("Show fewer") : qsTr("Show all %1 apps").arg(page.installed.length); sub: ""; navigates: true; chevron: false; onActivated: page.appAll = !page.appAll }
        }
    }

    SetCard {
        id: everydayCard
        heading: qsTr("Everyday")
        tone: page.tone
        note: qsTr("Folders open in Files. Choosing an app here sets it for every kind of file it can open, not just one. The terminal is the one Super+Return, the taskbar and Open terminal here start.")

        Repeater {
            model: page.everyday
            delegate: SetRow {
                id: ev
                required property var modelData
                title: ev.modelData.title
                sub: page.roleSub(ev.modelData)

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: ev.modelData.current
                    options: ev.modelData.options
                    emptyText: qsTr("Unavailable")
                    onChosen: function (v) {
                        page.setDefault(ev.modelData.id, v);
                    }
                }
            }
        }

        SetRow {
            visible: page.probed && page.everyday.length === 0
            icon: "warn"
            title: qsTr("The default apps could not be read")
            sub: page.probeNote !== "" ? page.probeNote
                 : qsTr("The helper that lists them gave no answer · Settings asks again when it reopens")
        }
    }

    // batch 5: a section whose list is empty is not drawn (it was an empty section that still took
    // its share of the page's spacing: two of them left a ~100 px hole under Everyday)
    SetCard {
        id: mediaCard
        heading: qsTr("Photos & media")
        visible: page.media.length > 0
        tone: page.tone
        note: qsTr("To begin with, music opens in Media and photos open in Photos.")

        Repeater {
            model: page.media
            delegate: SetRow {
                id: md
                required property var modelData
                title: md.modelData.title
                sub: page.roleSub(md.modelData)

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: md.modelData.current
                    options: md.modelData.options
                    emptyText: qsTr("Unavailable")
                    onChosen: function (v) {
                        page.setDefault(md.modelData.id, v);
                    }
                }
            }
        }
    }

    SetCard {
        id: documentsCard
        heading: qsTr("Documents")
        visible: page.documents.length > 0
        tone: page.tone
        note: qsTr("To begin with, plain text opens in Notes and PDFs open in Reader.")

        Repeater {
            model: page.documents
            delegate: SetRow {
                id: dc
                required property var modelData
                title: dc.modelData.title
                sub: page.roleSub(dc.modelData)

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: dc.modelData.current
                    options: dc.modelData.options
                    emptyText: qsTr("Unavailable")
                    onChosen: function (v) {
                        page.setDefault(dc.modelData.id, v);
                    }
                }
            }
        }
    }

    // only after a change was made: what it did, or what went wrong
    SetCard {
        heading: qsTr("Last change")
        tone: page.tone
        visible: page.lastNote !== "" || page.lastFailed

        SetRow {
            icon: page.lastFailed ? "warn" : "check"
            title: page.lastFailed ? qsTr("The change did not fully take") : qsTr("Default changed")
            sub: page.lastNote !== "" ? page.lastNote
                                      : qsTr("The change gave no readable answer · the list above shows what is set now")
        }
    }

    SetCard {
        heading: qsTr("Starting with the desktop")
        tone: page.tone

        SetRow {
            icon: "rocket"
            title: qsTr("Startup apps")
            sub: qsTr("What opens by itself when you sign in")
            navigates: true
            onActivated: Bus.openSettings("startup")
        }
    }
}
