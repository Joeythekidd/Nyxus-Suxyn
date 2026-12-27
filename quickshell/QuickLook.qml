pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// QuickLook.qml: one preview for the whole desktop (W2-17). Files (and so every Open and Save dialog, which is Files)
// shows it through files/FiQuickLook.qml, Start shows it over its own card, and Launcher.qml shows it over the screen for the
// desktop's icons (nyxus_desktop.py asks through `qs ipc call quicklook preview`). It covers its parent.
//
//   pictures   in full, a GIF moves
//   PDF        every page: Page Down / Page Up, the wheel, or the arrows under the page
//   text       the first 64 KiB, and it scrolls
//   music and video   play right here (PhotosVideo, the player Photos uses) and stop when the preview closes
//   the rest   what the host puts in `more`; without it the name, and what is inside an archive
//
// The host owns the keys. It calls key(k, modifiers) first; true means it was one of ours:
//   Page Down / Page Up   next / previous page (or screenful of text)
//   K play or pause · J / L ten seconds back / on · M sound off
// Space, Escape, Enter and the arrows are the host's (close, open, next file).
//
// A PDF page is drawn by pdftoppm in a process of its own (startfind.py look), never by the shell.
Item {
    id: ql

    property bool shown: false
    property string path: ""
    property var info: ({})              // what `files-io.py info` says of `path`
    property bool fetch: false           // true: ask files-io.py here (a host without a file helper of its own)
    // one glass surface per panel: a host whose window is behind (Files) gives the sheet of glass this stands on; without one
    // the preview is a page of the host's own panel (Start) and covers it with a plain ground
    property Component panel: null
    property Component more: null        // shown for a folder, an archive and what has no preview
    property string hint: qsTr("Arrow keys: next file  ·  Enter opens  ·  Space or Esc closes")
    property int maxWidth: 880
    property int maxHeight: 640
    property int inset: 24
    property real scrimRadius: Theme.r1

    signal closed()
    signal opened(string path)

    visible: ql.shown && ql.path.length > 0

    readonly property var d: ql.fetch ? ql._own : (ql.info || ({}))
    readonly property bool ready: ql.d.ok !== undefined
    readonly property string fileName: ql.path.replace(/\/+$/, "").split("/").pop() || "/"
    // "media" | "image" | "pdf" | "text" | "more" | "loading"
    readonly property string mode: {
        if (!ql.ready) return "loading";
        if (ql.d.ok !== true || ql.d.dir || ql.d.broken) return "more";
        if (ql.d.kind === "audio" || ql.d.kind === "video") return "media";
        if (ql.d.previewKind === "pdf" || (/\.pdf$/i.test(ql.path) && ql.look.ok !== false)) return "pdf";
        if (ql.d.previewKind === "image" && ql.d.src) return "image";
        if (ql.d.previewKind === "text") return "text";
        return "more";
    }

    // ── the facts, when the host has none ────────────────────────────
    property var _own: ({})
    property var look: ({})              // the last answer of `startfind.py look` for this file
    property int page: 1
    readonly property int pages: ql.look.pages || 0
    property string note: ""             // why a page or a file cannot be shown

    readonly property var player: media.item     // the player, while something plays

    function _start() {
        infoProc.running = false; lookProc.running = false; aheadProc.running = false;
        ql._own = ({}); ql.look = ({}); ql.page = 1; ql.note = "";
        textFlick.contentY = 0;
        if (!ql.visible) return;
        if (ql.fetch) {
            infoProc.of = ql.path;
            infoProc.command = ["python3", Quickshell.shellPath("files-io.py"), "info", ql.path];
            infoProc.running = true;
        }
    }
    onPathChanged: ql._start()
    onVisibleChanged: ql._start()
    onModeChanged: if (ql.visible && (ql.mode === "pdf" || ql.mode === "text") && ql.look.ok === undefined) ql.ask(1)

    function ask(n) {
        lookProc.running = false;
        lookProc.of = ql.path;
        lookProc.command = ["python3", Quickshell.shellPath("startfind.py"), "look", ql.path, String(n)];
        lookProc.running = true;
    }
    function turn(delta) {
        if (ql.mode !== "pdf" || ql.pages < 2) return false;
        var to = Math.max(1, Math.min(ql.pages, ql.page + delta));
        if (to !== ql.page) { ql.page = to; ql.ask(to); }
        return true;
    }
    function key(k, mods) {
        if (!ql.visible) return false;
        if (k === Qt.Key_PageDown || k === Qt.Key_PageUp) {
            const way = k === Qt.Key_PageDown ? 1 : -1;
            if (ql.turn(way)) return true;
            if (ql.mode !== "text") return false;
            textFlick.contentY = Math.max(0, Math.min(textFlick.contentHeight - textFlick.height, textFlick.contentY + way * textFlick.height * 0.9));
            return true;
        }
        if (ql.mode === "media" && !mods && (k === Qt.Key_K || k === Qt.Key_J || k === Qt.Key_L || k === Qt.Key_M) && ql.player) {
            ql.player.key(k, 0);
            return true;
        }
        return false;
    }

    Process {
        id: infoProc
        property string of: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (infoProc.of !== ql.path || !ql.visible) return;
                var j;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, name: ql.fileName, error: qsTr("This file could not be read.") }; }
                ql._own = j;
            }
        }
    }
    Process {
        id: lookProc
        property string of: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (lookProc.of !== ql.path || !ql.visible) return;
                var j;
                try { j = JSON.parse(String(this.text)); } catch (e) { return; }
                if (j.kind === "pdf" && j.page !== undefined && j.page !== ql.page) return;      // the page has moved on
                ql.note = j.ok ? "" : (j.error || qsTr("This page cannot be shown."));
                // a page that fails keeps the page count, so the ones after it can still be reached
                ql.look = j.ok || !ql.pages ? j : Object.assign({}, ql.look, { src: "" });
                if (j.ok && j.kind === "pdf" && j.page < j.pages) {         // have the next page ready
                    aheadProc.command = ["python3", Quickshell.shellPath("startfind.py"), "look", ql.path, String(j.page + 1)];
                    aheadProc.running = true;
                }
            }
        }
    }
    Process { id: aheadProc }

    function fileUrl(p) { return p ? "file://" + encodeURI(String(p)).replace(/#/g, "%23").replace(/\?/g, "%3F") : ""; }
    function kindGlyph() {
        if (ql.mode === "loading") return "clock";
        if (ql.d.dir) return "folder";
        var m = { image: "img", video: "film", audio: "music", archive: "box", pdf: "doc", doc: "doc", code: "code", text: "note" };
        return m[ql.d.kind] || "file";
    }
    function facts() {
        if (!ql.ready) return qsTr("Reading…");
        if (ql.d.ok !== true) return ql.d.error || qsTr("This file could not be read.");
        var e = ql.fileName.lastIndexOf(".") > 0 ? ql.fileName.split(".").pop().toUpperCase() : "";
        var parts = [ql.d.dir ? qsTr("Folder") : (e.length ? e : qsTr("File"))];
        if (ql.mode === "pdf" && ql.pages > 0) parts.push(ql.pages === 1 ? qsTr("1 page") : qsTr("%1 pages").arg(ql.pages));
        if (ql.d.dims) parts.push(ql.d.dims);
        if (ql.d.duration) parts.push(ql.d.duration);
        if (ql.d.sizeText) parts.push(String(ql.d.sizeText).replace(/ \(.*\)$/, ""));
        if (ql.d.modified) parts.push(ql.d.modified);
        if (ql.d.where) parts.push(ql.d.where);
        if (ql.mode === "text" && ql.look.cut) parts.push(qsTr("the first 64 KiB"));
        return parts.join("  ·  ");
    }

    Rectangle { anchors.fill: parent; radius: ql.scrimRadius; color: ql.panel ? Theme.soften(Theme.swaVoid, 0.62) : Qt.alpha(Theme.swaElevated, 1) }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onClicked: ql.closed()
        onWheel: function (w) { w.accepted = true; }
    }
    Item {
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * ql.inset, ql.maxWidth)
        height: Math.min(parent.height - 2 * ql.inset, ql.maxHeight)
        Accessible.role: Accessible.Dialog
        Accessible.name: qsTr("Quick Look: %1").arg(ql.fileName)
        Loader { anchors.fill: parent; active: ql.panel !== null && ql.visible; sourceComponent: ql.panel }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s4

            // ── the stage ────────────────────────────────────────────
            Item {
                id: stage
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: ql.mode !== "more" || !ql.more
                RoseFace {
                    asWell: true; roseRadius: Theme.rPlate
                    anchors.fill: parent
                    radius: Theme.r2
                    color: Theme.soften(Theme.swaVoid, 0.40)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.swaSeamInk, Theme.aRule)
                }
                BoardFrame { anchors.fill: parent; pool: false }          // T-0218
                Image {
                    id: pic
                    readonly property string want: ql.mode === "pdf" ? (ql.look.src || (ql.page === 1 && ql.d.previewKind === "pdf" ? ql.d.src : "") || "")
                                                 : (ql.mode === "image" && !gif.visible ? ql.d.src : "")
                    anchors.fill: parent
                    anchors.margins: Theme.s3
                    anchors.bottomMargin: ql.mode === "pdf" && ql.pages > 1 ? Theme.s3 + pager.height + Theme.s2 : Theme.s3
                    visible: (ql.mode === "image" || ql.mode === "pdf") && status === Image.Ready && source !== ""
                    source: ql.fileUrl(pic.want)
                    sourceSize.width: 1600
                    sourceSize.height: 1600
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    retainWhileLoading: true
                    smooth: true
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: ql.opened(ql.path) }
                }
                AnimatedImage {
                    id: gif
                    anchors.fill: parent
                    anchors.margins: Theme.s3
                    // a very large one is shown as a still picture instead
                    visible: ql.mode === "image" && /\.gif$/i.test(ql.path) && Number(ql.d.size || 0) < 24 * 1048576
                    source: visible ? ql.fileUrl(ql.path) : ""
                    playing: visible && !Prefs.reducedMotion
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                    TapHandler { onTapped: ql.opened(ql.path) }
                }
                WheelHandler {
                    property real sum: 0
                    enabled: ql.mode === "pdf"
                    onWheel: function (w) {
                        sum += w.angleDelta.y;
                        if (Math.abs(sum) >= 120) { ql.turn(sum < 0 ? 1 : -1); sum = 0; }
                    }
                }
                Flickable {
                    id: textFlick
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    visible: ql.mode === "text"
                    clip: true
                    contentWidth: width
                    contentHeight: words.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    Text {
                        id: words
                        width: textFlick.width
                        text: ql.mode === "text" ? (ql.look.kind === "text" ? ql.look.text : (ql.d.text || "")) : ""
                        color: Theme.swaTextSoft
                        font.family: Theme.swaNum
                        font.features: Theme.swaTnum
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WrapAnywhere
                        textFormat: Text.PlainText
                        renderType: Theme.textCrisp
                    }
                }
                // Made when there is something to play and gone with the preview, so nothing goes on sounding.
                Loader {
                    id: media
                    readonly property string want: ql.visible && ql.mode === "media" ? ql.path : ""
                    anchors.fill: parent
                    anchors.margins: 1
                    onWantChanged: {
                        media.source = "";
                        if (media.want.length) media.setSource("PhotosVideo.qml", { source: media.want, active: true, autoPlay: true });
                    }
                }
                Column {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: ql.mode === "media" ? -Theme.s10 * 2 : 0
                    width: parent.width - 2 * Theme.s6
                    spacing: Theme.s3
                    visible: ql.mode === "loading" || ql.mode === "more" || (ql.mode === "media" && ql.d.kind === "audio")
                             || ((ql.mode === "pdf" || ql.mode === "image") && !pic.visible && !gif.visible)
                    // T-0171: the file's or folder's own picture, the one Files shows for it; "Reading" keeps its clock
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 48; height: 48
                        LookIcons.Art {
                            id: qlArt
                            anchors.centerIn: parent
                            size: 48
                            source: ql.mode === "loading" ? "" : LookIcons.entryArt({ "dir": ql.d.dir === true, "path": ql.path, "kind": ql.d.kind || "",
                                                                                     "type": ql.fileName.lastIndexOf(".") > 0 ? ql.fileName.split(".").pop() : "" })
                        }
                        SetGlyph {
                            mx: Theme.mx
                            visible: !qlArt.drawn
                            anchors.centerIn: parent
                            name: ql.kindGlyph()
                            size: 48
                            color: Theme.swaAccInk
                        }
                    }
                    Text {
                        visible: text.length > 0
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        textFormat: Text.PlainText
                        text: ql.note.length ? ql.note
                              : ql.d.locked ? qsTr("Locked with a password")
                              : ql.d.members && ql.d.members.length ? ql.d.members.slice(0, 12).join("\n")
                              : ql.mode === "more" && ql.d.ok ? (ql.d.dir ? (ql.d.sizeText || "") : qsTr("There is no preview for this kind of file.")) : ""
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                        elide: Text.ElideRight
                        maximumLineCount: 14
                        renderType: Theme.textCrisp
                    }
                }
                // which page, and the way to the others
                Row {
                    id: pager
                    visible: ql.mode === "pdf" && ql.pages > 1
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.s2
                    spacing: Theme.s3
                    SetButton { small: true; icon: "chevl"; enabled: ql.page > 1; Accessible.name: qsTr("Previous page"); onClicked: ql.turn(-1) }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("%1 of %2").arg(ql.page).arg(ql.pages)
                        color: Theme.swaTextValue
                        font.family: Theme.swaNum
                        font.features: Theme.swaTnum
                        font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                    SetButton { small: true; icon: "chev"; enabled: ql.page < ql.pages; Accessible.name: qsTr("Next page"); onClicked: ql.turn(1) }
                }
            }
            Loader {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: ql.mode === "more" && ql.more !== null
                active: visible && ql.visible
                sourceComponent: ql.more
            }

            // ── its name and the facts ───────────────────────────────
            Text {
                Layout.fillWidth: true
                visible: stage.visible
                textFormat: Text.PlainText
                text: ql.d.name || ql.fileName
                color: Theme.swaTextValue
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tHead
                font.weight: Font.DemiBold
                elide: Text.ElideMiddle
                renderType: Theme.textCrisp
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: -Theme.s3
                visible: stage.visible
                textFormat: Text.PlainText
                text: ql.facts()
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: (ql.mode === "pdf" && ql.pages > 1 ? qsTr("Page Up and Page Down turn the pages") + "  ·  "
                           : ql.mode === "media" ? qsTr("K plays and pauses") + "  ·  " : "") + ql.hint
                    color: Theme.swaTextLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                SetButton { text: qsTr("Open"); primary: true; onClicked: ql.opened(ql.path) }
                SetButton { text: qsTr("Close"); onClicked: ql.closed() }
            }
        }
    }
}
