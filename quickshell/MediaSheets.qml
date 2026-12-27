pragma ComponentBehavior: Bound
// MediaSheets — the Media app's dialogs (app/media 2026-11-30), one veil, one
// card, the AppSheet grammar: Esc cancels, Enter does the main thing, the
// sheet holds the keyboard while it is up.
//   name     a playlist name (new, rename, save results / Up Next)
//   info     Get Info: everything about one file; corrections Media keeps
//            (title, artist, album…) without rewriting the file
//   smart    the smart-playlist editor with a live count
//   station  add a radio station, or play any stream address once
//   keys     the keyboard map
import Quickshell
import QtQuick
import QtQuick.Layouts
import "MediaLib.js" as ML
import "NyxOpen.js" as NyxOpen
import "./appkit"

FocusScope {
    id: sh
    property var app
    readonly property var a: sh.app
    property string which: ""
    readonly property bool open: sh.which.length > 0
    signal closed()
    visible: sh.open

    function close() { sh.which = ""; sh.closed(); }

    // ── name ──
    property string nameTitle: ""
    property var nameCb: null
    function askName(title, init, cb) {
        sh.nameTitle = title;
        sh.nameCb = cb;
        nameField.text = init || "";
        sh.which = "name";
        nameField.inputItem.forceActiveFocus();
        selectSoon.target = nameField;
        selectSoon.restart();
    }
    // The field takes focus a frame later and puts the cursor at the end on
    // focus-in; selecting after that means typing REPLACES the suggested name
    // (found by the harness: "New Playlist" + typing gave "New PlaylistTest List").
    Timer {
        id: selectSoon
        property var target: null
        interval: 60
        onTriggered: if (selectSoon.target) { selectSoon.target.inputItem.forceActiveFocus(); selectSoon.target.inputItem.selectAll(); }
    }
    function acceptName() {
        var t = nameField.text.trim();
        if (!t.length) return;
        var cb = sh.nameCb;
        sh.close();
        if (cb) cb(t);
    }

    // ── info ──
    property string infoPath: ""
    property var info: ({})
    property var infoTrack: null
    function showInfo(path) {
        if (!path || String(path).indexOf("://") > 0) return;
        sh.infoPath = path;
        sh.info = ({});
        sh.infoTrack = sh.a.byPath[path] || null;
        var t = sh.infoTrack || {};
        fTitle.text = t.title || ""; fArtist.text = t.artist || ""; fAlbum.text = t.album || "";
        fAA.text = t.albumArtist || ""; fGenre.text = t.genre || ""; fYear.text = t.year ? String(t.year) : "";
        fTrack.text = t.track ? String(t.track) : ""; fDisc.text = t.disc ? String(t.disc) : "";
        sh.which = "info";
        sh.a.run(["info", path], function (j) { if (j && sh.infoPath === path) sh.info = j; });
        Qt.callLater(function () { fTitle.inputItem.forceActiveFocus(); });
    }
    function saveInfo() {
        var lib = sh.info.library || {};
        var tags = sh.info.tags || {};
        // A field equal to what the FILE says is not a correction.
        function want(v, fileV) { v = String(v || "").trim(); return v === String(fileV || "").trim() ? "" : v; }
        var fileTitle = tags.TITLE || "", fileArtist = tags.ARTIST || "", fileAlbum = tags.ALBUM || "";
        var req = {
            title: want(fTitle.text, fileTitle || lib.title), artist: want(fArtist.text, fileArtist || lib.artist),
            album: want(fAlbum.text, fileAlbum || lib.album), albumArtist: want(fAA.text, tags.ALBUMARTIST || lib.albumArtist),
            genre: want(fGenre.text, tags.GENRE || lib.genre), year: want(fYear.text, lib.year || ""),
            track: want(fTrack.text, lib.track || ""), disc: want(fDisc.text, lib.disc || "")
        };
        var p = sh.infoPath;
        sh.close();
        sh.a.run(["edit", p, JSON.stringify(req)], function () { sh.a.refresh(); sh.a.say(qsTr("Saved in Media — the file itself is unchanged")); });
    }
    function resetInfo() {
        var p = sh.infoPath;
        sh.close();
        sh.a.run(["edit", p, JSON.stringify({ title: "", artist: "", album: "", albumArtist: "", genre: "", year: "", track: "", disc: "" })],
                 function () { sh.a.refresh(); sh.a.say(qsTr("Back to the file's own tags")); });
    }

    // ── smart ──
    property var draft: ({ name: "", match: "all", rules: [], limit: 0, sort: "added" })
    property string draftOld: ""
    function editSmart(def) {
        sh.draftOld = def ? def.name : "";
        sh.draft = def ? { name: def.name, match: def.match || "all", rules: JSON.parse(JSON.stringify(def.rules || [])), limit: def.limit || 0, sort: def.sort || "added" }
                       : { name: qsTr("Smart Playlist"), match: "all", rules: [{ field: "genre", op: "contains", value: "" }], limit: 0, sort: "added" };
        smartName.text = sh.draft.name;
        smartLimit.text = sh.draft.limit ? String(sh.draft.limit) : "";
        sh.which = "smart";
        smartName.inputItem.forceActiveFocus();
        selectSoon.target = smartName;
        selectSoon.restart();
    }
    function setRule(i, patch) {
        var d = JSON.parse(JSON.stringify(sh.draft));
        d.rules[i] = Object.assign({}, d.rules[i], patch);
        if (patch.field) {
            var k = ML.fieldKind(patch.field);
            d.rules[i].op = ML.OPS[k][0].value;
            d.rules[i].value = k === "bool" ? "1" : (k === "date" ? "30" : "");
        }
        sh.draft = d;
    }
    function addRule() { var d = JSON.parse(JSON.stringify(sh.draft)); d.rules.push({ field: "artist", op: "contains", value: "" }); sh.draft = d; }
    function dropRule(i) { var d = JSON.parse(JSON.stringify(sh.draft)); d.rules.splice(i, 1); sh.draft = d; }
    readonly property int draftCount: sh.which === "smart" ? ML.smartCount(sh.a.tracks, Object.assign({}, sh.draft, { limit: parseInt(smartLimit.text) || 0 })) : 0
    function saveSmart() {
        var d = Object.assign({}, sh.draft, { name: smartName.text.trim() || qsTr("Smart Playlist"), limit: parseInt(smartLimit.text) || 0 });
        var old = sh.draftOld;
        sh.close();
        sh.a.run(["smart", "save", JSON.stringify(d)].concat(old ? [old] : []), function (j) {
            if (j && j.ok) { sh.a.refresh(); sh.a.openDetail("smart", j.name); sh.a.say(qsTr("Saved “%1”").arg(j.name)); }
        });
    }

    // ── station ──
    property bool stationPlay: false
    function askStation(playNow) {
        sh.stationPlay = playNow;
        stName.text = ""; stUrl.text = ""; stGenre.text = "";
        sh.which = "station";
        Qt.callLater(function () { (playNow ? stUrl : stName).inputItem.forceActiveFocus(); });
    }
    readonly property bool urlOk: /^(https?|mms|rtsp|icy):\/\/\S+$/.test(stUrl.text.trim())
    function saveStation(play) {
        var u = stUrl.text.trim();
        if (!sh.urlOk) return;
        var n = stName.text.trim() || u;
        var keep = !sh.stationPlay || stName.text.trim().length > 0;
        sh.close();
        if (keep) sh.a.run(["radio", "add", n, u, stGenre.text.trim()], function (j) { if (j && j.ok === false) sh.a.say(String(j.error)); sh.a.refresh(); });
        if (play) sh.a.playPaths([u], 0, false, n);
    }

    function showKeys() { sh.which = "keys"; keysFocus.forceActiveFocus(); }

    // ── the veil ──
    Rectangle {
        anchors.fill: parent
        color: Theme.soften(Theme.swaVoid, 0.62)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: sh.close(); onWheel: function (w) { w.accepted = true; } }
    }
    Keys.onPressed: function (ev) {
        if (ev.key === Qt.Key_Escape) { sh.close(); ev.accepted = true; return; }
        if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && !(ev.modifiers & Qt.ShiftModifier)) {
            if (sh.which === "name") sh.acceptName();
            else if (sh.which === "info") sh.saveInfo();
            else if (sh.which === "smart") sh.saveSmart();
            else if (sh.which === "station") sh.saveStation(sh.stationPlay);
            else sh.close();
            ev.accepted = true;
        }
    }

    component SheetCard: Item {
        id: sc
        property string title: ""
        property int cardW: 460
        default property alias body: scCol.data
        anchors.centerIn: parent
        width: Math.min(sc.cardW, parent.width - 2 * Theme.s8)
        height: Math.min(scCol.implicitHeight + 2 * Theme.s7, parent.height - 2 * Theme.s7)
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 3; lifted: true; floorOn: true; ground: Theme.swaElevated }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        ColumnLayout {
            id: scCol
            x: Theme.s7; y: Theme.s7
            width: sc.width - 2 * Theme.s7
            spacing: Theme.s4
            Text { textFormat: Text.PlainText; text: sc.title; color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
        }
    }
    component Label: Text {
        textFormat: Text.PlainText
        color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
    }

    // ══ NAME ══
    SheetCard {
        visible: sh.which === "name"
        title: sh.nameTitle
        SetField {
            id: nameField
            Layout.fillWidth: true
            placeholder: qsTr("Name")
            FieldMenu { target: nameField.inputItem }
            onAccepted: sh.acceptName()
        }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            AppGhost { mark: qsTr("Cancel"); onTapped: sh.close() }
            SetButton { text: qsTr("Save"); primary: true; onClicked: sh.acceptName() }
        }
    }

    // ══ INFO ══
    SheetCard {
        visible: sh.which === "info"
        cardW: 820
        title: qsTr("Get info")
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s7
            ColumnLayout {
                Layout.preferredWidth: 280
                Layout.alignment: Qt.AlignTop
                spacing: Theme.s3
                MediaArt { bleed: Theme.mxBleed
                    Layout.preferredWidth: 180; Layout.preferredHeight: 180
                    art: sh.infoTrack ? sh.infoTrack.art : ""
                    seed: sh.infoTrack ? (sh.infoTrack.album || sh.infoTrack.title) : ""
                    radius: Theme.r2
                }
                Repeater {
                    model: {
                        var au = sh.info.audio || {}, st = sh.info.stats || {}, t = sh.infoTrack || {}, out = [];
                        function add(k, v) { if (v !== undefined && v !== null && String(v).length && v !== 0) out.push({ k: k, v: String(v) }); }
                        add(qsTr("Format"), au.codec || String(t.format || "").toUpperCase());
                        add(qsTr("Bit rate"), au.bitrate ? Math.round(au.bitrate / 1000) + " kbps" : "");
                        add(qsTr("Sample rate"), au.rate ? (au.rate / 1000) + " kHz" : "");
                        add(qsTr("Bit depth"), au.bits ? au.bits + "-bit" : "");
                        add(qsTr("Channels"), au.layout || au.channels);
                        add(qsTr("Length"), au.duration ? ML.fmtTime(au.duration) : "");
                        add(qsTr("Size"), sh.info.size ? ML.bytes(sh.info.size) : "");
                        add(qsTr("Plays"), st.plays || qsTr("none yet"));
                        add(qsTr("Skips"), st.skips);
                        add(qsTr("Last played"), st.last ? ML.ago(st.last, sh.a.nowTs) : "");
                        add(qsTr("Added"), ML.dateStr(t.added));
                        add(qsTr("Lyrics"), sh.info.lyrics === undefined ? "" : (sh.info.lyrics ? qsTr("with the song") : qsTr("none found")));
                        return out;
                    }
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Label { renderType: Theme.textCrisp; Layout.preferredWidth: 96; textFormat: Text.PlainText; text: modelData.k }
                        Text { Layout.fillWidth: true; textFormat: Text.PlainText; text: modelData.v; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp }
                    }
                }
                Row {
                    spacing: 2
                    Repeater {
                        model: 5
                        Item {
                            id: is
                            required property int index
                            width: 20; height: 20
                            readonly property int cur: sh.infoTrack ? sh.a.ratingOf(sh.infoTrack) : 0
                            MediaGlyph { anchors.centerIn: parent; name: is.cur > is.index ? "star-fill" : "star"; size: 16; color: is.cur > is.index ? Theme.swaWeaveGlow : Theme.swaTextLabel }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: sh.a.rate([sh.infoPath], is.cur === is.index + 1 ? 0 : is.index + 1) }
                        }
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.s3
                GridLayout {
                    Layout.fillWidth: true
                    columns: 4
                    columnSpacing: Theme.s4
                    rowSpacing: Theme.s3
                    Label { renderType: Theme.textCrisp; text: qsTr("Title") }
                    SetField { id: fTitle; Layout.columnSpan: 3; Layout.fillWidth: true; FieldMenu { target: fTitle.inputItem } }
                    Label { renderType: Theme.textCrisp; text: qsTr("Artist") }
                    SetField { id: fArtist; Layout.columnSpan: 3; Layout.fillWidth: true; FieldMenu { target: fArtist.inputItem } }
                    Label { renderType: Theme.textCrisp; text: qsTr("Album") }
                    SetField { id: fAlbum; Layout.columnSpan: 3; Layout.fillWidth: true; FieldMenu { target: fAlbum.inputItem } }
                    Label { renderType: Theme.textCrisp; text: qsTr("Album artist") }
                    SetField { id: fAA; Layout.columnSpan: 3; Layout.fillWidth: true; FieldMenu { target: fAA.inputItem } }
                    Label { renderType: Theme.textCrisp; text: qsTr("Genre") }
                    SetField { id: fGenre; Layout.fillWidth: true; FieldMenu { target: fGenre.inputItem } }
                    Label { renderType: Theme.textCrisp; text: qsTr("Year") }
                    SetField { id: fYear; numeric: true; Layout.preferredWidth: 90 }
                    Label { renderType: Theme.textCrisp; text: qsTr("Track") }
                    SetField { id: fTrack; numeric: true; Layout.preferredWidth: 90 }
                    Label { renderType: Theme.textCrisp; text: qsTr("Disc") }
                    SetField { id: fDisc; numeric: true; Layout.preferredWidth: 90 }
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Changes are kept by Media as corrections — the music file itself is never rewritten, so nothing can damage it. “Use the file's tags” removes them.")
                    color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                }
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: sh.infoPath
                    color: Theme.swaTextSoft; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; wrapMode: Text.WrapAnywhere; renderType: Theme.textCrisp
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    AppGhost { compact: true; icon: "folder"; mark: qsTr("Show in Files"); onTapped: Quickshell.execDetached(NyxOpen.open(String(sh.infoPath).replace(/\/[^/]*$/, ""))) }
                    AppGhost { compact: true; icon: "copy"; mark: qsTr("Copy path"); onTapped: sh.a.copyText(sh.infoPath) }
                    AppGhost { compact: true; icon: "restart"; mark: qsTr("Use the file's tags"); visible: !!(sh.infoTrack && sh.infoTrack.edited); onTapped: sh.resetInfo() }
                    Item { Layout.fillWidth: true }
                    AppGhost { mark: qsTr("Cancel"); onTapped: sh.close() }
                    SetButton { text: qsTr("Save"); primary: true; onClicked: sh.saveInfo() }
                }
            }
        }
    }

    // ══ SMART ══
    SheetCard {
        visible: sh.which === "smart"
        cardW: 720
        title: sh.draftOld ? qsTr("Edit smart playlist") : qsTr("New smart playlist")
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            SetField { id: smartName; Layout.fillWidth: true; placeholder: qsTr("Name"); FieldMenu { target: smartName.inputItem } }
            Label { renderType: Theme.textCrisp; text: qsTr("Match") }
            AppSeg {
                small: true
                options: [{ value: "all", label: qsTr("All rules") }, { value: "any", label: qsTr("Any rule") }]
                value: sh.draft.match
                onSelected: function (v) { sh.draft = Object.assign({}, sh.draft, { match: v }); }
            }
        }
        Repeater {
            model: sh.draft.rules
            delegate: RowLayout {
                id: rr
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: Theme.s3
                readonly property string kind: ML.fieldKind(rr.modelData.field)
                AppGhost {
                    id: fieldBtn
                    compact: true
                    Layout.preferredWidth: 140
                    mark: (ML.FIELDS.filter(function (f) { return f.value === rr.modelData.field; })[0] || { label: "?" }).label
                    onTapped: {
                        var rows = ML.FIELDS.map(function (f) { return { label: f.label, check: f.value === rr.modelData.field, action: function () { sh.setRule(rr.index, { field: f.value }); } }; });
                        var g = fieldBtn.mapToItem(null, 0, fieldBtn.height);
                        sh.a.menuAt(g.x, g.y, qsTr("Field"), rows);
                    }
                }
                AppGhost {
                    id: opBtn
                    compact: true
                    Layout.preferredWidth: 170
                    mark: ((ML.OPS[rr.kind] || []).filter(function (o) { return o.value === rr.modelData.op; })[0] || { label: "?" }).label
                    onTapped: {
                        var rows = (ML.OPS[rr.kind] || []).map(function (o) { return { label: o.label, check: o.value === rr.modelData.op, action: function () { sh.setRule(rr.index, { op: o.value }); } }; });
                        var g = opBtn.mapToItem(null, 0, opBtn.height);
                        sh.a.menuAt(g.x, g.y, qsTr("Condition"), rows);
                    }
                }
                AppSeg {
                    visible: rr.kind === "bool"
                    small: true
                    options: [{ value: "1", label: qsTr("Yes") }, { value: "0", label: qsTr("No") }]
                    value: String(rr.modelData.value) === "0" ? "0" : "1"
                    onSelected: function (v) { sh.setRule(rr.index, { value: v }); }
                }
                SetField {
                    id: valField
                    visible: rr.kind !== "bool"
                    Layout.fillWidth: true
                    numeric: rr.kind === "num" || rr.kind === "date"
                    placeholder: rr.kind === "date" ? qsTr("days") : qsTr("value")
                    text: String(rr.modelData.value === undefined ? "" : rr.modelData.value)
                    onEdited: function (t) { var d = JSON.parse(JSON.stringify(sh.draft)); d.rules[rr.index].value = t; sh.draft = d; }
                }
                Item { Layout.fillWidth: rr.kind === "bool" }
                AppGhost { compact: true; icon: "x"; onTapped: sh.dropRule(rr.index) }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            AppGhost { compact: true; icon: "plus"; mark: qsTr("Add a rule"); onTapped: sh.addRule() }
            Item { Layout.fillWidth: true }
            Label { renderType: Theme.textCrisp; text: qsTr("At most") }
            SetField { id: smartLimit; numeric: true; Layout.preferredWidth: 70; placeholder: "∞" }
            Label { renderType: Theme.textCrisp; text: qsTr("songs, by") }
            AppSeg {
                small: true
                options: [{ value: "added", label: qsTr("Newest") }, { value: "plays", label: qsTr("Most played") }, { value: "rating", label: qsTr("Rating") },
                          { value: "title", label: qsTr("A–Z") }, { value: "random", label: qsTr("Random") }]
                value: sh.draft.sort
                onSelected: function (v) { sh.draft = Object.assign({}, sh.draft, { sort: v }); }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Text {
                textFormat: Text.PlainText
                text: sh.draftCount === 1 ? qsTr("1 song matches right now") : qsTr("%1 songs match right now").arg(sh.draftCount)
                color: sh.draftCount ? Theme.swaTealInk : Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp
            }
            Item { Layout.fillWidth: true }
            AppGhost { mark: qsTr("Cancel"); onTapped: sh.close() }
            SetButton { text: qsTr("Save"); primary: true; onClicked: sh.saveSmart() }
        }
    }

    // ══ STATION ══
    SheetCard {
        visible: sh.which === "station"
        cardW: 560
        title: sh.stationPlay ? qsTr("Play a stream") : qsTr("Add a radio station")
        Label { renderType: Theme.textCrisp; text: qsTr("Address") }
        SetField { id: stUrl; Layout.fillWidth: true; numeric: true; placeholder: "https://…"; invalid: stUrl.text.length > 0 && !sh.urlOk; FieldMenu { target: stUrl.inputItem } }
        Label { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: sh.stationPlay ? qsTr("Name (fill this in to also save it as a station)") : qsTr("Name") }
        SetField { id: stName; Layout.fillWidth: true; placeholder: qsTr("Station name"); FieldMenu { target: stName.inputItem } }
        Label { renderType: Theme.textCrisp; text: qsTr("Genre (optional)") }
        SetField { id: stGenre; Layout.fillWidth: true; placeholder: qsTr("Jazz, News, Lo-fi…"); FieldMenu { target: stGenre.inputItem } }
        Text {
            Layout.fillWidth: true
            text: qsTr("Media connects to the station only when you press play. Streams play through the same Sound & EQ chain.")
            color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
        }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            AppGhost { mark: qsTr("Cancel"); onTapped: sh.close() }
            AppGhost { visible: !sh.stationPlay; mark: qsTr("Save"); onTapped: sh.saveStation(false) }
            SetButton { text: sh.stationPlay ? qsTr("Play") : qsTr("Save and play"); primary: true; onClicked: sh.saveStation(true) }
        }
    }

    // ══ KEYS ══
    SheetCard {
        visible: sh.which === "keys"
        cardW: 760
        title: qsTr("Keyboard shortcuts")
        Item { id: keysFocus; focus: sh.which === "keys"; width: 1; height: 1 }
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: Theme.s5
            rowSpacing: Theme.s2
            Repeater {
                model: [
                    ["Space", qsTr("Play / pause")], ["Ctrl+→ / Ctrl+←", qsTr("Next / previous song")],
                    ["→ / ←", qsTr("Forward / back 5 s (Shift: 30 s)")], ["Ctrl+↑ / Ctrl+↓", qsTr("Volume up / down")],
                    ["M", qsTr("Mute")], ["S / R", qsTr("Shuffle / repeat")],
                    ["L", qsTr("Love the playing song")], ["Ctrl+F or /", qsTr("Search")],
                    ["Enter", qsTr("Play the selected song")], ["Delete", qsTr("Remove from playlist / Up Next")],
                    ["Ctrl+A", qsTr("Select all songs")], ["Ctrl / Shift click", qsTr("Pick several songs")],
                    ["Ctrl+L", qsTr("Lyrics")], ["Ctrl+U", qsTr("Up Next")],
                    ["Ctrl+I", qsTr("Get info")], ["Ctrl+N", qsTr("New playlist")],
                    ["Ctrl+Shift+N", qsTr("New smart playlist")], ["Ctrl+O", qsTr("Play files")],
                    ["Ctrl+M", qsTr("Mini player")], ["Ctrl+1 … 9", qsTr("Home, Songs, Albums, Artists, Genres, Now Playing, Up Next, Sound, Sources")],
                    ["Alt+← / Alt+→", qsTr("Back / forward")], ["Middle-click", qsTr("Play next")],
                    ["F5", qsTr("Rescan the library")], ["? or F1", qsTr("This list")]
                ]
                delegate: Item {
                    id: kr
                    required property var modelData
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    implicitHeight: 28
                    Rectangle { property color swaInk: Theme.swaFill(Theme.swaWashDim, 0.12); SwaPool {}
                        id: kbd
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(44, kt.implicitWidth + 2 * Theme.s3); height: 22; radius: 5
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashDim, 0.12); border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.7)
                        Text { id: kt; anchors.centerIn: parent; textFormat: Text.PlainText; text: kr.modelData[0]; color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                    }
                    Text {
                        x: 150; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 150
                        textFormat: Text.PlainText
                        text: kr.modelData[1]; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            SetButton { text: qsTr("Close"); primary: true; onClicked: sh.close() }
        }
    }
}
