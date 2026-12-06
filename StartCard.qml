// Nyxus Suxyn — THE START CARD (Daily). Redesign build phase, 2026-11-28.
//
// This is a PORT of the approved mockup, not an edit of the old Daily layout:
//   source   ~/Nyxus-Suxyn/.preview-home/shell/StartCard.qml
//   render   ~/Nyxus-Suxyn/.preview-home/shots/StartCanon[-magma].png   (start)
//            .../AllApps[-magma].png  (all)   .../StartSearch[-magma].png  (search)
// One card, 608 x 672. No left rail, no APPS grid on the first view, no
// right-hand panel. A fixed header (script greeting, date, the one control:
// search), one scrolling column, and on the first view an account footer.
// The structure, the spacing and every type size below are the mockup's; what
// changed is only where the content comes from: the mockup's literal sample
// lists are replaced by the Launcher's real data, and every row does something.
//
//   view "start"   PINNED 6 x 2  ·  RECENT | QUICK FOLDERS side by side  ·  footer
//   view "all"     ‹ Start  ·  All apps  ·  A to Z rows under letter rules
//   view "search"  BEST MATCH hero row  ·  grouped result rows
//
// THE MATERIAL is StartSlab (the canonical widget glass with a 0.90 floor,
// LAYOUT_GRAMMAR 1b/1c) plus the GlassMaterial rim light. Nothing here draws
// a layer by hand.
//
// ICONS (grammar 9c2): an APP is a squircle plate; a SYSTEM item (a folder, a
// recent file, lock) is a ring-less glyph in a row that follows the look.
// The etched-crystal tiles (GlassTile / CrystalGem) are not used here.
//
// `launcher` is the Launcher window. It owns the data, search, the keyboard
// cursor and every action; this file only shows them and calls back.
// CutRectFine: the approved render's own anti-aliased shape (see CutRectFine.qml). The shared
// CutRect has hard, stepped edges, which showed as a dotted outline round the app plates.
import "StartCalc.js" as StartCalc
import QtQuick
import QtQuick.Effects
import Quickshell
import "./appkit"

Item {
    id: start

    required property var launcher
    property date now: new Date()
    property bool open: true
    // where the card sits on the screen, for the rim light's screen-space sweep
    property real paneScreenX: 0
    property real paneScreenY: 0
    property real screenW: 1920
    property real screenH: 1080


    // ── THE GRAMMAR TOKENS THEME LOST (2026-11-28) ──────────────────────────────────────────
    // These fifteen were Theme.qml's own, committed at 8edfaaa, and were deleted when be8bddb
    // pushed a stale staging copy over the tree. An undefined token in QML is a silent
    // `undefined`, not an error: the card still mapped at the right size and drew NOTHING - no
    // greeting, no pinned tiles, no recent rows, no quick folders - while `start state` cheerfully
    // reported it open. They live here, with Theme's own values and reasons, until Theme carries
    // them again; then this block is deleted and `start.` goes back to `Theme.`.
    //
    // ⚠ wStart is 560 and gramRow* are 36/44/56/72. They are NOT Theme.wColumn (680) and NOT
    // Theme.rowCompact..rowHero (40/64/76/96): wColumn was raised for the Settings window and the
    // row names are aliased to the live Settings rows, so building this card from those makes it
    // 120 px wider and every row 20 px taller than the one the owner approved. The approved render
    // (.preview-home/shots/StartCanon.png) is 608 x 672. Theme.qml said this in its own comment.
    readonly property int wStart:         560  // Start content column (card = wStart + 2*s8 = 608)
    readonly property int gramRowCompact:  36  // grammar s4: dense lists, search results
    readonly property int gramRowBase:     44  // grammar s4: the default list row
    readonly property int gramRowRoomy:    56  // grammar s4: a row with a subtitle; the hero search field
    readonly property int gramRowHero:     72  // grammar s4: the one row a surface leads with

    // The script hero and the line-height ladder (grammar s6b), every one on the 4 px grid.
    readonly property real heroScriptMul: 1.6
    readonly property int  tHero: Math.round(Theme.tDisplay * Theme.scriptScale * start.heroScriptMul)
    readonly property int  opticalScript: Theme.s2   // Caveat's capital overshoot: optical, never layout
    readonly property int  lhHero:    56
    readonly property int  lhDisplay: 40
    readonly property int  lhTitle:   28
    readonly property int  lhHead:    24
    readonly property int  lhLabel:   16

    // The app plate (grammar s6c / 9c2 / 9c3) is Theme's again: Theme.plateTop / plateMid /
    // plateFoot / plateEdge, which follow the look (the same values this block used to carry).

    width: start.wStart + 2 * Theme.s8
    height: Theme.hStart

    // ---- ids the Launcher's search / keyboard code reaches into ---------------------------
    property alias dSearch: dSearch
    property alias pinRep: pinRep
    property alias appRep: appRep
    property alias dGridScroll: dGridScroll
    property alias alphaRep: alphaRep
    property alias dAlphaScroll: dAlphaScroll
    property alias listRep: listRep
    property alias dListScroll: dListScroll

    // ---- which of the three views ----------------------------------------------------------
    readonly property string view: launcher.searching ? "search"
                                 : (launcher.activeCat === "all" ? "start" : "all")
    readonly property bool hero: view !== "all"
    function showStart() { launcher.activeCat = "all"; launcher.query = ""; dSearch.text = ""; }
    function showAll()   { launcher.activeCat = "allapps"; launcher.query = ""; dSearch.text = ""; }

    // Theme.lookLayer[] holds hex STRINGS; Theme.soften() needs a colour
    readonly property color hot0: Qt.color(Theme.lookLayer[0])
    readonly property color ink5: Qt.color(Theme.lookLayer[5])
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1

    // ---- real content ------------------------------------------------------------------------
    readonly property var pinned: launcher.pinnedApps
    // RECENT shows three rows, the height of the three Quick Folder rows beside it
    readonly property var recent: {
        var r = launcher.recentFiles, out = [];
        for (var i = 0; i < r.length && out.length < 3; i++) out.push(r[i]);
        return out;
    }
    // QUICK FOLDERS is a 2 x 3 grid: the first six places that exist on this machine
    readonly property var folders: {
        var p = launcher.startPlaces, out = [];
        for (var i = 0; i < p.length && out.length < 6; i++) out.push(p[i]);
        return out;
    }
    readonly property var footActs: [
        { key: "settings", label: qsTr("Settings") },
        { key: "lock",     label: qsTr("Lock") },
        { key: "power",    label: qsTr("Power") }
    ]

    // ---- icons -----------------------------------------------------------------------------------
    function iconSrc(icon) {
        var s = String(icon || "");
        if (s === "") return "";
        // by look: on Magma the house app icons come from the Magma overlay theme (LookIcons.qml)
        return LookIcons.path(s);
    }
    // App tier: every app renders on a squircle plate. The NYXUS app icons carry their own plate;
    // a logo that arrives as bare artwork (a disc, a bird, a game mark, anything from outside the
    // house theme) gets one here: same radius, same gradient, same padding, its colours untouched.
    // The rule is the grammar's (9c2), with no exceptions: an app is ALWAYS on a squircle plate.
    // So the only icons that go without one drawn here are the NYXUS app icons, which already
    // are one; everything else - a brand logo, a themed disc, a generic launcher icon - gets it.
    readonly property var bareNyxus: ["nyxus-cards"]      // NYXUS-named, but bare artwork
    function isPlated(icon, src) {
        var s = String(icon || "");
        return s.indexOf("nyxus-") !== 0 || bareNyxus.indexOf(s) >= 0;
    }
    // GRAMMAR 9b: a system glyph is a HOUSE glyph, by SetGlyph name (SetIcons.js), never an icon-theme
    // file loaded by path. The place names are SetIcons aliases for the house drawings of each folder.
    function placeGlyph(n) {
        if (n === "Home" || n === "Downloads" || n === "Documents" || n === "Pictures" || n === "Projects"
                || n === "Desktop" || n === "Music" || n === "Videos")
            return n;
        return "folder";
    }
    // A recent file's mark is typographic, as drawn in the approved render: "M" for prose,
    // "{" for code and data. Other kinds take the house glyph for what they are.
    function fileMono(n) {
        var e = String(n || "").toLowerCase();
        if (/\.(md|markdown|txt|rst|org|log)$/.test(e)) return "M";
        if (/\.(json|ya?ml|toml|xml|ini|conf|sh|py|js|ts|qml|c|h|cpp|rs|go|lua|css|html?)$/.test(e)) return "{";
        return "";
    }
    // ... and they take it from the same house set as the folders beside them (SetGlyph names), so
    // the two lists carry one weight.
    function fileGlyph(n) {
        var e = String(n || "").toLowerCase();
        if (/\.(png|jpe?g|gif|webp|svg|bmp|avif|tiff?|heic)$/.test(e)) return "img";
        if (/\.(mp3|flac|wav|ogg|m4a|opus|aac)$/.test(e))             return "music";
        if (/\.(mp4|mkv|webm|mov|avi|m4v)$/.test(e))                  return "film";
        if (/\.(zip|tar|gz|xz|7z|rar|zst|bz2|tgz)$/.test(e))          return "box";
        if (/\.(pdf|epub|djvu|docx?|odt|rtf)$/.test(e))               return "doc";
        if (/\.(xlsx?|ods|csv)$/.test(e))                             return "sheet";
        if (/\.(pptx?|odp)$/.test(e))                                 return "slides";
        return "note";
    }
    function esc(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
    function marked(name, q) {
        var n = String(name || ""), h = String(q || "").trim();
        var i = h === "" ? -1 : n.toLowerCase().indexOf(h.toLowerCase());
        if (i < 0) return esc(n);
        return esc(n.substring(0, i)) + "<b>" + esc(n.substring(i, i + h.length)) + "</b>" + esc(n.substring(i + h.length));
    }
    function kindWord(r) {
        if (!r) return "";
        if (r.kind === "run") return qsTr("Command");
        if (r.kind === "action") return qsTr("Action");
        if (r.kind === "window") return qsTr("Window");
        if (r.kind === "web") return qsTr("Web");
        if (r.kind === "settings") return qsTr("Setting");
        if (r.kind === "morefiles") return qsTr("Files");
        if (r.kind === "file") return String(r.icon) === "text-x-generic" ? qsTr("File") : qsTr("Folder");
        return qsTr("Application");
    }
    function groupWord(g) {
        if (g === "run") return qsTr("Run");
        if (g === "nomatch") return qsTr("No match");
        if (g === "actions") return qsTr("Actions");
        if (g === "windows") return qsTr("Open windows");
        if (g === "web") return qsTr("Web");
        return g === "settings" ? qsTr("Settings") : (g === "files" ? qsTr("Files") : (g === "folders" ? qsTr("Folders") : (g === "more" ? qsTr("Search") : qsTr("Applications"))));
    }
    // Every result in a group, the best match included: the approved frame reads "5 results"
    // over four rows because the fifth is the best match above them.
    function groupCount(g) {
        var rows = launcher.resultRows, n = 0;
        for (var i = 0; i < rows.length; i++) if (rows[i].group === g) n++;
        return n;
    }

    // ---- dragging an app (INTERACTION_GAPS 12) ---------------------------------------------------
    // A pinned tile dragged INSIDE the grid is re-ordered. Any app dragged OUT of the card is put
    // where it was dropped: below the card is the bar (pin it there), anywhere else is the desktop
    // (add a shortcut). Both are the actions the right-click menu already offers, reached by hand.
    // The pointer is implicitly grabbed while the button is down, so the release is still ours
    // after it has left the card.
    property string dragHint: ""
    function dragZone(item, cx, cy) {
        var p = item.mapToItem(start, cx, cy);
        if (p.x >= 0 && p.y >= 0 && p.x <= start.width && p.y <= start.height) return "";
        return p.y > start.height ? "bar" : "desktop";
    }
    function dragHintFor(zone) {
        return zone === "bar" ? qsTr("Release to pin to the bar")
             : zone === "desktop" ? qsTr("Release to add to the desktop") : "";
    }
    function pinSlotAt(gx, gy) {
        var cw = Theme.s10 * 2 + Theme.s6, ch = Theme.s4 + Theme.s10 + Theme.s4 + start.lhLabel + Theme.s4;
        var col = Math.max(0, Math.min(5, Math.floor(gx / cw)));
        var row = Math.max(0, Math.floor(gy / ch));
        return Math.max(0, Math.min(start.pinned.length - 1, row * 6 + col));
    }

    // ---- actions ---------------------------------------------------------------------------------
    function openPlace(p) { launcher.openPath(p); }
    function footAct(key) {
        if (key === "settings") { launcher.openQmlSettings(""); return; }
        if (key === "power") { Bus.togglePower(); return; }
        if (key === "lock") { Bus.launcherOpen = false; Quickshell.execDetached(["loginctl", "lock-session"]); }
    }

    // ---- keyboard cursor: what the Launcher's kb* functions ask this card -----------------------
    // Sections that are on screen right now, in reading order. The Launcher filters empty ones.
    function kbSectionList() {
        if (view === "search") return ["list"];
        if (view === "all")    return ["apps", "back"];
        return ["pins", "more", "recent", "places", "foot"];
    }
    function kbCount(sec) {
        if (sec === "pins")   return start.pinned.length;
        if (sec === "more")   return 1;
        if (sec === "back")   return 1;
        if (sec === "recent") return start.recent.length;
        if (sec === "places") return start.folders.length;
        if (sec === "foot")   return 1 + start.footActs.length;
        return -1;   // "apps" and "list" are the Launcher's own
    }
    function kbCols(sec) {
        if (sec === "pins")   return 6;
        if (sec === "places") return 2;
        if (sec === "foot")   return 1 + start.footActs.length;
        if (sec === "apps")   return launcher.alphaMode ? 1 : 6;
        return 1;
    }
    function kbItemFor(sec, idx) {
        if (sec === "pins")   return pinRep.itemAt(idx);
        if (sec === "more")   return moreLink;
        if (sec === "back")   return backLink;
        if (sec === "recent") return recentRep.itemAt(idx);
        if (sec === "places") return placeRep.itemAt(idx);
        if (sec === "foot")   return idx === 0 ? account : footRep.itemAt(idx - 1);
        if (sec === "apps")   return launcher.alphaMode ? alphaRep.itemAt(idx) : appRep.itemAt(idx);
        return listRep.itemAt(idx);
    }
    function kbFlickFor(sec) {
        if (sec === "apps") return launcher.alphaMode ? dAlphaScroll : dGridScroll;
        if (sec === "list") return dListScroll;
        return null;
    }
    // Enter on a cursor position that is not an app. Returns true when it was handled here.
    function kbActivate(sec, idx) {
        if (sec === "more") { start.showAll(); return true; }
        if (sec === "back") { start.showStart(); return true; }
        if (sec === "recent") { var r = start.recent[idx]; if (r) launcher.openPath(r.path); return true; }
        if (sec === "places") { var p = start.folders[idx]; if (p) start.openPlace(p.path); return true; }
        if (sec === "foot") {
            if (idx === 0) launcher.openQmlSettings("account");
            else start.footAct(start.footActs[idx - 1].key);
            return true;
        }
        return false;
    }
    // The Menu key on a cursor position that is not an app.
    function kbContext(sec, idx) {
        var it = kbItemFor(sec, idx);
        if (!it) return false;
        if (sec === "recent") { var r = start.recent[idx]; if (r) launcher.openFileContext(it, r.path, Qt.point(it.width / 2, it.height / 2), r.name, false, true); return true; }
        if (sec === "places") { var p = start.folders[idx]; if (p) launcher.openFileContext(it, p.path, Qt.point(it.width / 2, it.height / 2), p.name, true, false); return true; }
        return sec === "more" || sec === "back" || sec === "foot";
    }
    // Rows that fit in the scrolling views, for Page Up / Page Down.
    function kbPage(sec) {
        var fl = kbFlickFor(sec), it = kbItemFor(sec, 0);
        if (!fl || !it || it.height <= 0) return kbCols(sec);
        return Math.max(1, Math.floor(fl.height / Math.max(1, start.gramRowCompact + Theme.s2))) * kbCols(sec);
    }

    // a FILE's mark (grammar 9c2: a file is a SYSTEM item - no tile, no plate), in the look's
    // ink: the typographic mark the approved render draws ("M" for prose, "{" for code and
    // data), else the house glyph for its kind (start.fileGlyph). ONE treatment, shared by
    // RECENT and the search view's file results.
    // HOISTED to the document root (was nested ~12 sp inside `body`): an inline `component` must be a
    // direct child of the file's root object. Nested, the real QML loader can fail to resolve it on an
    // in-place reload ("FileMark is not a type" at the decl -> "Type StartCard unavailable"). 2026-11-29.
    component FileMark: Item {
        id: fm
        property string name: ""
        readonly property string mono: start.fileMono(fm.name)
        width: Theme.s9; height: Theme.s9
        Text { anchors.centerIn: parent; visible: fm.mono !== ""
            text: fm.mono; color: start.ink5
            font.family: Theme.fNum; font.pixelSize: Theme.tTitle; font.bold: true
            renderType: Theme.textCrisp }
        LookGlyph { anchors.centerIn: parent; visible: fm.mono === ""
            name: fm.mono === "" ? start.fileGlyph(fm.name) : "" }
    }

    // a section label: tLabel uppercase, letter-spaced; an optional quiet count on the right
    component SecLabel: Item {
        id: sl
        property string label: ""
        property string count: ""
        width: body.colW; height: lt.implicitHeight
        Text { id: lt; text: sl.label.toUpperCase(); color: Theme.textDim
            font.family: Theme.fUi; font.pixelSize: Theme.tLabel; lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel
            font.letterSpacing: Theme.trackLabel; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
        Text { anchors.right: parent.right; text: sl.count; color: Theme.textDim
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption; lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel
            renderType: Theme.textCrisp }
    }

    // the KEYBOARD-cursor wash every row and tile shares (and the lit best match / answer):
    // the look's accent wash and edge, fading in and out over Theme.durHover. The POINTER
    // is the shared HoverWash (soft wash + 1 px sheen, press dims) - hover and the keyboard
    // cursor each have exactly one treatment.
    component Wash: SmoothRect {
        property bool lit: true
        radius: Theme.r2
        color: Theme.soften(start.hot0, Theme.aWash)
        border.width: 1
        border.color: Theme.soften(Theme.copper, 0.55)     // copper weave: the keyboard cursor's edge is warm
        opacity: lit ? 1 : 0
        visible: opacity > 0.001
        Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
    }

    // an app icon: the NYXUS plate, or a plate drawn here for a bare logo, or the app's
    // initial on that plate. APPS ONLY: a file is a system item (FileMark, below).
    component AppIcon: Item {
        id: ai
        property string icon: ""
        property string name: ""
        property int size: Theme.s10
        // D10: list rows load their icon off the GUI thread (a long result list no longer blocks a frame);
        // the pinned tiles keep loading in place, so the deck never opens with holes
        property bool loadAsync: false
        readonly property string found: start.iconSrc(ai.icon)
        // An icon theme can name a file that is not there (a dead link, e.g. Humanity's
        // devices/48/printer.svg). That is "no icon", not an empty plate: fall through to
        // the letter tile.
        //
        // `dead` is SET by the Image, not read from it. Binding src to appImg.status was a
        // real loop - src decides `plated`, `plated` decides `logo`, `logo` is the Image's
        // width and sourceSize, and resizing the Image re-runs its load and moves `status`
        // (qs: "Binding loop detected for property src", StartCard.qml:355). One imperative
        // assignment on the way out breaks the cycle; `found` changing clears it, so an
        // icon that later resolves is not written off forever.
        property bool dead: false
        onFoundChanged: ai.dead = false
        readonly property string src: ai.dead ? "" : ai.found
        readonly property bool plated: ai.src !== "" && start.isPlated(ai.icon, ai.src)
        // An APP with no icon at all still sits on the standard plate, its initial where the
        // logo would be (9c2: an app is always on a plate).
        readonly property bool letterPlate: ai.src === ""
        readonly property real plateSize: ai.size - Theme.s2
        // brand logos are filled shapes: one step smaller than the line glyphs, so a row keeps one optical weight
        readonly property real logo: ai.plated ? (ai.size >= Theme.s10 ? Theme.s7 : Theme.s6) : ai.size
        width: size; height: size
        // CONTACT SHADOW (owner polish: "app plates with a fine top highlight and a contact
        // shadow"): a soft dark pool under every APP plate - the NYXUS icons' own plate (460 of
        // 512 units: the same box as ai.plateSize), a plate drawn here, a letter plate - set
        // Theme.s1 low and blurred over Theme.s2, in the deepest ground (Theme.void_, opaque:
        // the card's ground is itself near-black, so anything lighter does not read). Files
        // are not apps and never come here (FileMark).
        RectangularShadow {
            anchors.centerIn: parent; anchors.verticalCenterOffset: Theme.s1
            width: ai.plateSize; height: ai.plateSize
            radius: Theme.rPlate
            blur: Theme.s2
            color: Theme.void_
        }
        Item {
            visible: ai.plated || ai.letterPlate
            anchors.centerIn: parent; width: ai.plateSize; height: ai.plateSize
            CutRectFine {
                anchors.fill: parent; radius: Theme.rPlate
                gradTop: Theme.plateTop; gradMid: Theme.plateMid; gradFoot: Theme.plateFoot
                borderWidth: 1; borderColor: Theme.plateEdge
            }
            // THE FINE TOP HIGHLIGHT, as on the NYXUS plates beside it: a 1 px rule a hair
            // INSIDE the top edge (their arc sits 34 of 460 units in: Theme.s1 at this size),
            // fading to nothing at both ends. It sat ON the edge at Theme.lookOutlineW (2 px on
            // Magma), which read as a lit rim rather than a highlight.
            Rectangle {
                id: rule
                readonly property color acc: ai.icon === "chromium" ? Qt.color(Theme.plumGlow)
                                           : ai.icon === "steam" ? Qt.color(Theme.lookLayer[4]) : Qt.color(Theme.lookLayer[0])
                x: Theme.s4; y: Theme.s1; width: parent.width - 2 * Theme.s4; height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Theme.soften(rule.acc, 0) }
                    GradientStop { position: 0.5; color: Theme.soften(rule.acc, Theme.aFocus) }
                    GradientStop { position: 1.0; color: Theme.soften(rule.acc, 0) }
                }
            }
        }
        Image {
            id: appImg
            anchors.centerIn: parent; width: ai.logo; height: ai.logo
            visible: ai.src !== ""; source: ai.found
            asynchronous: ai.loadAsync
            opacity: ai.plated ? Theme.aLogo : 1
            sourceSize: Qt.size(Math.round(ai.logo * start.dpr), Math.round(ai.logo * start.dpr))
            fillMode: Image.PreserveAspectFit; smooth: true
            onStatusChanged: if (appImg.status === Image.Error) ai.dead = true
        }
        Text {
            visible: ai.letterPlate; anchors.centerIn: parent
            text: ai.name.charAt(0).toUpperCase()
            color: Qt.color(Theme.lookLayer[5])
            opacity: Theme.aLogo
            font.family: Theme.fUi; font.weight: Font.DemiBold
            font.pixelSize: ai.size >= Theme.s10 ? Theme.tHead : Theme.tBody
            renderType: Theme.textCrisp
        }
    }

    // a system glyph: a HOUSE glyph (SetGlyph), ring-less at Theme.s7 (20, the small tier),
    // in the look's ink, centred in a Theme.s9 box
    component LookGlyph: Item {
        id: lg
        property string name: ""
        property int size: Theme.s7
        property color tint: start.ink5
        width: Theme.s9; height: Theme.s9
        SetGlyph {
            visible: lg.name !== ""
            anchors.centerIn: parent
            name: lg.name !== "" ? lg.name : "folder"
            size: lg.size
            color: lg.tint
        }
    }

    // a pinned / grid app tile: icon on top, one label line
    component Tile: Item {
        Accessible.role: Accessible.Button
        Accessible.name: tl.app ? String(tl.app.name || "") : ""
        Accessible.focusable: true
        Accessible.onPressAction: tl.activated()
        id: tl
        property var app: null
        property bool hot: false
        property bool draggable: false
        signal activated()
        signal contextRequested(point pos)
        // while dragged, and when let go: the tile's CENTRE, in the tile's own coordinates
        signal dragMoved(real cx, real cy)
        signal dragDropped(real cx, real cy)
        readonly property alias hovered: tlHov.hovered
        readonly property bool dragging: tlDrag.active
        property real dragX: 0
        property real dragY: 0
        width: Theme.s10 * 2; height: Theme.s4 + Theme.s10 + Theme.s4 + start.lhLabel
        z: tl.dragging ? 20 : 0
        opacity: tl.dragging ? Theme.aFocus : 1
        transform: Translate { x: tl.dragX; y: tl.dragY }
        Wash { anchors.fill: parent; lit: tl.hot || tl.dragging }
        HoverWash { anchors.fill: parent; radius: Theme.r2
            hovered: tlHov.hovered && !tl.dragging; pressed: tlTap.pressed }
        AppIcon { icon: tl.app ? tl.app.icon : ""; name: tl.app ? tl.app.name : ""; size: Theme.s10
            x: Theme.px((parent.width - Theme.s10) / 2); y: Theme.s4 }
        Text { width: Theme.textRoom(parent.width - 2 * Theme.s2, Theme.s2); x: Math.round((parent.width - width) / 2); y: Theme.s4 + Theme.s10 + Theme.s4
            text: tl.app ? tl.app.name : ""; color: Theme.textMuted; horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel
            renderType: Theme.textCrisp }
        HoverHandler { id: tlHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tlTap; acceptedButtons: Qt.LeftButton; onTapped: tl.activated() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { tl.contextRequested(ep.position); } }
        DragHandler {
            id: tlDrag
            enabled: tl.draggable
            target: null
            acceptedButtons: Qt.LeftButton
            onActiveTranslationChanged: {
                if (!active) return;
                tl.dragX = activeTranslation.x; tl.dragY = activeTranslation.y;
                tl.dragMoved(tl.width / 2 + tl.dragX, tl.height / 2 + tl.dragY);
            }
            onActiveChanged: {
                if (active) return;
                var cx = tl.width / 2 + tl.dragX, cy = tl.height / 2 + tl.dragY;
                tl.dragX = 0; tl.dragY = 0;
                tl.dragDropped(cx, cy);
            }
        }
    }

    // a list row: icon, name (with the match in bold), an optional hint line, the kind on the right
    component AppRow: Item {
        Accessible.role: Accessible.Button
        Accessible.name: ar.app ? String(ar.app.name || "") : ""
        Accessible.focusable: true
        Accessible.onPressAction: ar.activated()
        id: ar
        property var app: null
        property string kind: ""
        property string hint: ""
        property string hi: ""
        property bool hot: false
        property int rh: start.gramRowBase
        property bool draggable: false
        signal activated()
        signal contextRequested(point pos)
        signal dragMoved(real cx, real cy)
        signal dragDropped(real cx, real cy)
        readonly property bool dragging: arDrag.active
        property real dragX: 0
        property real dragY: 0
        z: ar.dragging ? 20 : 0
        opacity: ar.dragging ? Theme.aFocus : 1
        transform: Translate { x: ar.dragX; y: ar.dragY }
        readonly property bool isFile: ar.app !== null && ar.app.kind === "file" && String(ar.app.icon) === "text-x-generic"
        // GRAMMAR 9c2: a settings page and a folder are SYSTEM items - a ring-less glyph in the
        // row, following the look - never an app plate.
        readonly property string sysGlyph: ar.app === null ? ""
            : (ar.app.kind === "action" || ar.app.kind === "window" || ar.app.kind === "web") ? String(ar.app.glyph || "gear")
            : ar.app.kind === "settings" ? "gear"
            : (ar.app.kind === "file" && !ar.isFile) ? "folder" : ""
        readonly property int iconSize: ar.rh >= start.gramRowRoomy ? Theme.s10 : Theme.s9
        width: body.colW; height: rh
        Wash { anchors.fill: parent; lit: ar.hot }
        HoverWash { anchors.fill: parent; radius: Theme.r2
            hovered: arHov.hovered && !ar.dragging; pressed: arTap.pressed }
        AppIcon {
            visible: ar.sysGlyph === "" && !ar.isFile
            icon: ar.app ? String(ar.app.icon || "") : ""; name: ar.app ? String(ar.app.name || "") : ""
            loadAsync: true
            size: ar.iconSize; x: Theme.s4; anchors.verticalCenter: parent.verticalCenter
        }
        // GRAMMAR 9c2 (lead ruling S9): a FILE result is a system item - the bare mark Recent
        // shows, in the look's ink, never the violet tile
        FileMark {
            visible: ar.isFile
            name: ar.isFile ? String(ar.app.name || "") : ""
            x: Theme.px(Theme.s4 + (ar.iconSize - width) / 2); anchors.verticalCenter: parent.verticalCenter
        }
        LookGlyph {
            visible: ar.sysGlyph !== ""
            name: ar.sysGlyph
            x: Theme.px(Theme.s4 + (ar.iconSize - width) / 2); anchors.verticalCenter: parent.verticalCenter
        }
        Column {
            x: Theme.s4 + ar.iconSize + Theme.s4; anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - kindText.width - Theme.s6 - Theme.s4
            Text { textFormat: Text.StyledText; width: parent.width; elide: Text.ElideRight
                text: ar.app ? start.marked(ar.app.name, ar.hi) : ""
                color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                lineHeightMode: Text.FixedHeight; lineHeight: Theme.lhBody; renderType: Theme.textCrisp }
            Text { visible: ar.hint !== ""; text: ar.hint; textFormat: Text.PlainText; color: Theme.textDim; width: parent.width; elide: Text.ElideRight
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption; lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel
                renderType: Theme.textCrisp }
        }
        Text { id: kindText
            anchors { right: parent.right; rightMargin: Theme.s6; verticalCenter: parent.verticalCenter }
            text: ar.kind; color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel; renderType: Theme.textCrisp }
        HoverHandler { id: arHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: arTap; acceptedButtons: Qt.LeftButton; onTapped: ar.activated() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { ar.contextRequested(ep.position); } }
        DragHandler {
            id: arDrag
            enabled: ar.draggable
            target: null
            acceptedButtons: Qt.LeftButton
            onActiveTranslationChanged: {
                if (!active) return;
                ar.dragX = activeTranslation.x; ar.dragY = activeTranslation.y;
                ar.dragMoved(ar.width / 2 + ar.dragX, ar.height / 2 + ar.dragY);
            }
            onActiveChanged: {
                if (active) return;
                var cx = ar.width / 2 + ar.dragX, cy = ar.height / 2 + ar.dragY;
                ar.dragX = 0; ar.dragY = 0;
                ar.dragDropped(cx, cy);
            }
        }
    }

    // ==== the slab: five layers from ONE component ==================================================
    StartSlab {
        id: slab
        anchors.fill: parent
        cornerRadius: Theme.r3
        level: 1
        floorOn: true
        ground: Theme.elevated
        // The floor is ONE token for every floating surface (grammar s1c,
        // owner 2026-11-28: 0.90 still ghosted over a bright window).
        // StartSlab's own default is still 0.90 for the widget lane, so this
        // surface names the token rather than inheriting a second number.
        floorAlpha: Theme.floorAlpha

        Item {
            id: body
            anchors.fill: parent
            z: 10
            readonly property int gut: Theme.s8          // 24
            readonly property int colW: width - 2 * gut  // 560

            // ---------- fixed header ----------
            Item {
                id: header
                // hero: the script ink sits optically level with the footer pad
                x: body.gut; y: body.gut - (start.hero ? Theme.s6 : 0); width: body.colW
                height: titleCol.height + Theme.s6 + search.height

                // THE GREETING'S GLOW (owner polish: "a faint glow on the Start greeting"): the shared
                // GreetingGlow, a soft ellipse of Theme.greetGlow (the look's plumGlow at greetGlowA)
                // behind the script line, sized to the ink it bathes (Theme.s8 past each end, Theme.s4
                // above and below the line). Only on the greeting: not under the All apps title.
                GreetingGlow {
                    visible: start.view !== "all"
                    x: greet.x - Theme.s8
                    y: titleCol.y + greet.y - Theme.s4
                    width: greet.contentWidth + 2 * Theme.s8
                    height: greet.height + 2 * Theme.s4
                }

                Column {
                    id: titleCol
                    spacing: Theme.s2
                    Item {
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Back to Start")
                        Accessible.focusable: true
                        Accessible.onPressAction: start.showStart()
                        id: backLink
                        visible: start.view === "all"
                        width: backRow.width; height: backRow.height
                        readonly property bool hot: launcher.kbIs("back", 0) || backHov.hovered
                        Row {
                            id: backRow
                            spacing: Theme.s4
                            Text { text: "‹"; color: backLink.hot ? Theme.text : Theme.textMuted; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle
                                lineHeightMode: Text.FixedHeight; lineHeight: start.lhTitle; renderType: Theme.textCrisp }
                            Text { text: qsTr("Start"); color: backLink.hot ? Theme.text : Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                lineHeightMode: Text.FixedHeight; lineHeight: Theme.lhBody
                                anchors.verticalCenter: parent.verticalCenter; renderType: Theme.textCrisp }
                        }
                        HoverHandler { id: backHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: start.showStart() }
                    }
                    Text {
                        id: greet
                        // hero: Caveat (Theme.fScript), scaled by Theme.scriptScale, NEVER negative tracking
                        text: start.view === "all" ? (launcher.alphaMode ? qsTr("All apps") : launcher.catLabel(launcher.activeCat))
                                                   : launcher.helloLine
                        color: Theme.text
                        x: start.view === "all" ? 0 : -start.opticalScript
                        width: body.colW + (start.view === "all" ? 0 : start.opticalScript); elide: Text.ElideRight
                        font.family: start.view === "all" ? Theme.uiFont(Theme.tTitle) : Theme.fScript
                        font.pixelSize: start.view === "all" ? Theme.tTitle : start.tHero
                        font.letterSpacing: start.view === "all" ? 0 : Theme.trackScript
                        font.weight: start.view === "all" ? Font.DemiBold : Font.Bold
                        lineHeightMode: Text.FixedHeight; lineHeight: start.view === "all" ? start.lhTitle : start.lhHero
                        renderType: Theme.textCrisp
                    }
                    Text {
                        text: start.view === "all"
                              ? (launcher.rosterApps.length + " " + qsTr("apps") + (launcher.alphaMode ? "  ·  " + qsTr("A to Z") : ""))
                              : Qt.formatDate(start.now, "dddd · d MMMM")
                        color: Theme.textMuted; font.family: Theme.fUi
                        font.pixelSize: start.hero ? Theme.tHead : Theme.tBody
                        lineHeightMode: Text.FixedHeight; lineHeight: start.hero ? start.lhHead : Theme.lhBody
                        renderType: Theme.textCrisp
                    }
                }

                // the ONE control: search (hero, full width)
                Item {
                    id: search
                    y: titleCol.height + Theme.s6
                    width: parent.width; height: start.hero ? start.gramRowRoomy : start.gramRowBase
                    readonly property bool typing: dSearch.text !== ""
                    readonly property int textX: Theme.s6 + Theme.s6 + Theme.s4
                    // The field's well. Round corners take the analytic edge (SmoothRect): at 1x the
                    // Shape-drawn arc of a 2 px rule is a visible stair. The CUT panel look keeps
                    // CutRect, which is the component that knows how to chamfer.
                    readonly property color wellColor: Theme.soften(Theme.void_, Theme.aBorder)
                    // FOCUS (owner polish): the field lights when it has FOCUS, not once something is
                    // typed. The well keeps its rest edge; the lit FocusRing (below) is the one focus
                    // treatment, fading in over Theme.durQuick. Start opens with the caret in the field
                    // (Launcher.searchFocusSoon), so the opened card shows the ring.
                    readonly property color wellEdge: Theme.soften(Theme.lookSeam, Theme.aBorder)
                    SmoothRect { anchors.fill: parent; visible: Prefs.panelChamfer <= 0; radius: Theme.r2
                        color: search.wellColor; border.width: Theme.lookOutlineW; border.color: search.wellEdge }
                    CutRectFine { anchors.fill: parent; visible: Prefs.panelChamfer > 0; radius: Theme.r2
                        color: search.wellColor; borderWidth: Theme.lookOutlineW; borderColor: search.wellEdge }
                    FocusRing { anchors.fill: parent; radius: Theme.r2; active: dSearch.activeFocus }
                    Text {
                        x: Theme.s6; anchors.verticalCenter: parent.verticalCenter
                        text: "⌕"; color: search.typing ? start.hot0 : Theme.textDim
                        font.family: Theme.fUi; font.pixelSize: Theme.tHead; lineHeightMode: Text.FixedHeight; lineHeight: start.lhHead
                        renderType: Theme.textCrisp
                    }
                    Text {
                        x: search.textX; anchors.verticalCenter: parent.verticalCenter
                        visible: !search.typing
                        text: qsTr("Search applications, files and settings…")
                        color: Theme.textDim; font.family: Theme.fUi
                        font.pixelSize: start.hero ? Theme.tHead : Theme.tBody
                        lineHeightMode: Text.FixedHeight; lineHeight: start.hero ? start.lhHead : Theme.lhBody
                        renderType: Theme.textCrisp
                    }
                    // Phase 10: the search box gets the shell's standard right-click (Cut / Copy / Paste /
                    // Select all) over the whole box, like every other text field.
                    FieldMenu { target: dSearch }
                    TextInput {
                        id: dSearch
                        x: search.textX; width: parent.width - search.textX - Theme.s6
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.text; font.family: Theme.fUi
                        font.pixelSize: start.hero ? Theme.tHead : Theme.tBody
                        renderType: Theme.textCrisp
                        verticalAlignment: TextInput.AlignVCenter
                        selectByMouse: true
                        selectionColor: Theme.soften(start.hot0, Theme.aRule)
                        clip: true
                        focus: true
                        onTextChanged: launcher.query = text
                        onAccepted: launcher.acceptSearch()
                        Keys.onPressed: function (event) {
                            if (launcher.kbKey(event))
                                event.accepted = true;
                        }
                        cursorDelegate: Rectangle {
                            width: 1; height: Theme.lhBody
                            color: start.hot0
                            SequentialAnimation on opacity {
                                running: dSearch.activeFocus
                                loops: Animation.Infinite
                                NumberAnimation { to: 0; duration: Theme.durBase }
                                NumberAnimation { to: 1; duration: Theme.durBase }
                            }
                        }
                    }
                }
            }

            // ---------- scrolling viewport (one column) ----------
            Item {
                id: viewport
                x: body.gut; y: header.y + header.height + Theme.s8
                width: body.colW
                height: body.height - y - (start.view === "start" ? footer.height + Theme.s8 : Theme.s8)
                clip: true

                // ===== START =====
                Column {
                    visible: start.view === "start"
                    width: body.colW; spacing: Theme.s9

                    Column {
                        spacing: Theme.s4
                        Item {
                            id: pinHead
                            width: body.colW; height: pinLabel.height
                            // right-click: Start's own pin menu (All apps, Reset Start pins), reachable with no pins left
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { launcher.openPinsContext(pinHead, ep.position); } }
                            SecLabel { id: pinLabel; label: qsTr("Pinned") }
                            // The way into All apps. At rest the header is exactly the approved one: the
                            // label, and the quiet count on the right. Point at the header (anywhere along
                            // it) or Tab to it, and the count gives way to "All apps ›"; a click or Enter
                            // goes there. The approved frame shows no link, so none is drawn until asked for.
                            Item {
                                Accessible.role: Accessible.Link
                                Accessible.name: qsTr("All apps")
                                Accessible.focusable: true
                                Accessible.onPressAction: start.showAll()
                                id: moreLink
                                anchors.fill: parent
                                readonly property bool hot: launcher.kbIs("more", 0) || moreHov.hovered
                                Text { anchors.right: parent.right
                                    text: moreLink.hot ? qsTr("All apps") + "  ›" : start.pinned.length
                                    color: moreLink.hot ? Theme.text : Theme.textDim
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption; lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel
                                    renderType: Theme.textCrisp }
                                HoverHandler { id: moreHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: start.showAll() }
                            }
                        }
                        Grid {
                            id: pinGrid
                            columns: 6; columnSpacing: Theme.s6; rowSpacing: Theme.s4
                            Repeater {
                                id: pinRep
                                model: start.pinned
                                Tile {
                                    id: pinTile
                                    required property var modelData
                                    required property int index
                                    app: modelData
                                    hot: launcher.kbIs("pins", index)
                                    draggable: true
                                    onActivated: launcher.launch(modelData.exec)
                                    onContextRequested: function (pos) { launcher.openAppContext(pinTile, modelData, pos); }
                                    onDragMoved: function (cx, cy) { start.dragHint = start.dragHintFor(start.dragZone(pinTile, cx, cy)); }
                                    onDragDropped: function (cx, cy) {
                                        start.dragHint = "";
                                        var zone = start.dragZone(pinTile, cx, cy);
                                        if (zone !== "") { launcher.dragOut(modelData, zone); return; }
                                        var g = pinTile.mapToItem(pinGrid, cx, cy);
                                        launcher.startPinMoveTo(modelData, start.pinSlotAt(g.x, g.y));
                                    }
                                }
                            }
                        }
                        Column {
                            id: pinEmpty
                            visible: start.pinned.length === 0
                            width: body.colW; spacing: Theme.s3
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { launcher.openPinsContext(pinEmpty, ep.position); } }
                            Text {
                                width: body.colW; wrapMode: Text.WordWrap
                                text: qsTr("Nothing pinned yet. Right-click any app and choose Pin to Start.")
                                color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                lineHeightMode: Text.FixedHeight; lineHeight: Theme.lhBody; renderType: Theme.textCrisp
                            }
                            // D7: the way back with nothing left to right-click
                            Text {
                                id: pinRestore
                                Accessible.role: Accessible.Link
                                Accessible.name: text
                                Accessible.onPressAction: launcher.startPinsReset()
                                text: qsTr("Restore the default pins") + "  \u203a"
                                color: restoreHov.hovered ? Theme.text : Theme.copper
                                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.Medium
                                font.underline: restoreHov.hovered
                                lineHeightMode: Text.FixedHeight; lineHeight: Theme.lhBody; renderType: Theme.textCrisp
                                HoverHandler { id: restoreHov; cursorShape: Qt.PointingHandCursor }
                                // a link fires on release however long it was held (no long-press swallow)
                                TapHandler { longPressThreshold: 0; onTapped: launcher.startPinsReset() }
                            }
                        }
                    }

                    // owner exception: two columns side by side inside the one column
                    Row {
                        spacing: Theme.s6
                        Column {
                            spacing: Theme.s4; width: Theme.px((body.colW - Theme.s6) / 2)
                            SecLabel { label: qsTr("Recent"); width: parent.width }
                            Column {
                                spacing: Theme.s2
                                Repeater {
                                    id: recentRep
                                    model: start.recent
                                    Item {
                                        Accessible.role: Accessible.Button
                                        Accessible.name: String(rc.modelData.name || rc.modelData.path)
                                        Accessible.focusable: true
                                        Accessible.onPressAction: launcher.openPath(rc.modelData.path)
                                        id: rc
                                        required property var modelData
                                        required property int index
                                        width: Theme.px((body.colW - Theme.s6) / 2); height: start.gramRowCompact
                                        Wash { anchors.fill: parent; lit: launcher.kbIs("recent", rc.index) }
                                        HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: rcHov.hovered; pressed: rcTap.pressed }
                                        // GRAMMAR 9c2: a recent FILE is a system item, so it is a glyph in a row - no tile
                                        FileMark { name: rc.modelData.name; anchors.verticalCenter: parent.verticalCenter }
                                        Text { x: Theme.s9 + Theme.s4; width: parent.width - Theme.s9 - Theme.s4 - Theme.s2; anchors.verticalCenter: parent.verticalCenter
                                            text: rc.modelData.name; elide: Text.ElideMiddle; color: Theme.text
                                            font.family: Theme.fUi; font.pixelSize: Theme.tBody; lineHeightMode: Text.FixedHeight; lineHeight: Theme.lhBody
                                            renderType: Theme.textCrisp }
                                        HoverHandler { id: rcHov; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { id: rcTap; acceptedButtons: Qt.LeftButton; onTapped: launcher.openPath(rc.modelData.path) }
                                        TapHandler { acceptedButtons: Qt.RightButton
                                            onTapped: function (ep) { launcher.openFileContext(rc, rc.modelData.path, ep.position, rc.modelData.name, false, true); } }
                                    }
                                }
                                // empty state: the column stays, and says why it is empty
                                Text {
                                    visible: start.recent.length === 0
                                    width: Theme.px((body.colW - Theme.s6) / 2); wrapMode: Text.WordWrap
                                    topPadding: Theme.s4
                                    text: qsTr("Files you open will show up here.")
                                    color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                    lineHeightMode: Text.FixedHeight; lineHeight: Theme.lhBody; renderType: Theme.textCrisp
                                }
                            }
                        }
                        Column {
                            spacing: Theme.s4; width: Theme.px((body.colW - Theme.s6) / 2)
                            SecLabel { label: qsTr("Quick folders"); width: parent.width }
                            Grid {
                                columns: 2; spacing: Theme.s2
                                Repeater {
                                    id: placeRep
                                    model: start.folders
                                    Item {
                                        Accessible.role: Accessible.Button
                                        Accessible.name: String(pl.modelData.name || pl.modelData.path)
                                        Accessible.focusable: true
                                        Accessible.onPressAction: start.openPlace(pl.modelData.path)
                                        id: pl
                                        required property var modelData
                                        required property int index
                                        width: Theme.px(((body.colW - Theme.s6) / 2 - Theme.s2) / 2); height: start.gramRowCompact
                                        Wash { anchors.fill: parent; lit: launcher.kbIs("places", pl.index) }
                                        HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: plHov.hovered; pressed: plTap.pressed }
                                        // GRAMMAR 9c2: tiles/plates are for APPS. A folder is a glyph in a row and follows the look
                                        LookGlyph { name: start.placeGlyph(pl.modelData.name); anchors.verticalCenter: parent.verticalCenter }
                                        Text { x: Theme.s9 + Theme.s4; width: parent.width - Theme.s9 - Theme.s4; anchors.verticalCenter: parent.verticalCenter
                                            text: pl.modelData.name; elide: Text.ElideRight; color: Theme.text
                                            font.family: Theme.fUi; font.pixelSize: Theme.tBody; lineHeightMode: Text.FixedHeight; lineHeight: Theme.lhBody
                                            renderType: Theme.textCrisp }
                                        HoverHandler { id: plHov; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { id: plTap; acceptedButtons: Qt.LeftButton; onTapped: start.openPlace(pl.modelData.path) }
                                        TapHandler { acceptedButtons: Qt.RightButton
                                            onTapped: function (ep) { launcher.openFileContext(pl, pl.modelData.path, ep.position, pl.modelData.name, true, false); } }
                                    }
                                }
                            }
                        }
                    }
                }

                // ===== ALL APPS (A to Z) =====
                Flickable {
                    id: dAlphaScroll
                    visible: start.view === "all" && launcher.alphaMode
                    anchors.fill: parent
                    contentHeight: az.height + Theme.s10
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: az
                        width: body.colW; spacing: 0
                        Repeater {
                            id: alphaRep
                            model: launcher.alphaMode ? launcher.rosterApps : []
                            Column {
                                id: azItem
                                required property var modelData
                                required property int index
                                readonly property bool first: launcher.alphaFirst(index)
                                width: body.colW
                                Item {
                                    visible: azItem.first; width: parent.width
                                    height: azItem.first ? (azItem.index === 0 ? Theme.s8 : Theme.s9 - Theme.s2) : 0
                                    Text { x: Theme.s4 + Theme.s9 + Theme.s4; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2
                                        text: launcher.alphaLetter(azItem.modelData); color: start.hot0
                                        font.family: Theme.fUi; font.pixelSize: Theme.tLabel; lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel
                                        font.weight: Font.DemiBold; font.letterSpacing: Theme.trackLabel; renderType: Theme.textCrisp }
                                    Rectangle { anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2 + 6
                                        x: Theme.s4 + Theme.s9 + Theme.s4 + Theme.s8; width: parent.width - x; height: 1
                                        color: Theme.soften(Theme.lookSeam, Theme.aHover) }
                                }
                                AppRow {
                                    id: azRow
                                    app: azItem.modelData; rh: start.gramRowCompact
                                    hot: launcher.kbIs("apps", azItem.index)
                                    draggable: true
                                    onActivated: launcher.launch(azItem.modelData.exec)
                                    onContextRequested: function (pos) { launcher.openContextFor(azRow, azItem.modelData, pos); }
                                    onDragMoved: function (cx, cy) { start.dragHint = start.dragHintFor(start.dragZone(azRow, cx, cy)); }
                                    onDragDropped: function (cx, cy) {
                                        start.dragHint = "";
                                        var zone = start.dragZone(azRow, cx, cy);
                                        if (zone !== "") launcher.dragOut(azItem.modelData, zone);
                                    }
                                }
                            }
                        }
                    }
                }

                // ===== a category, as a tile grid (the same tiles as PINNED) =====
                Flickable {
                    id: dGridScroll
                    visible: start.view === "all" && !launcher.alphaMode
                    anchors.fill: parent
                    contentHeight: appGrid.height + Theme.s10
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Grid {
                        id: appGrid
                        columns: 6; columnSpacing: Theme.s6; rowSpacing: Theme.s4
                        Repeater {
                            id: appRep
                            model: (start.view === "all" && !launcher.alphaMode) ? launcher.rosterApps : []
                            Tile {
                                id: appTile
                                required property var modelData
                                required property int index
                                app: modelData
                                hot: launcher.kbIs("apps", index)
                                draggable: true
                                onActivated: launcher.launch(modelData.exec)
                                onContextRequested: function (pos) { launcher.openAppContext(appTile, modelData, pos); }
                                onDragMoved: function (cx, cy) { start.dragHint = start.dragHintFor(start.dragZone(appTile, cx, cy)); }
                                onDragDropped: function (cx, cy) {
                                    start.dragHint = "";
                                    var zone = start.dragZone(appTile, cx, cy);
                                    if (zone !== "") launcher.dragOut(modelData, zone);
                                }
                            }
                        }
                    }
                }

                // ===== SEARCH =====
                Flickable {
                    id: dListScroll
                    visible: start.view === "search"
                    anchors.fill: parent
                    contentHeight: results.height + Theme.s8
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: results
                        width: body.colW; spacing: 0

                        // "12*7.5", "15% of 80", "5 ft in cm": answered here. Enter or a tap copies the number.
                        Column {
                            visible: launcher.answer !== null
                            width: body.colW; spacing: Theme.s4
                            bottomPadding: Theme.s9
                            SecLabel { label: qsTr("Answer") }
                            Item {
                                Accessible.role: Accessible.Button
                                Accessible.name: qsTr("Copy answer: %1").arg(launcher.answer ? launcher.answer.text : "")
                                Accessible.focusable: true
                                Accessible.onPressAction: launcher.copyAnswer()
                                width: body.colW; height: start.gramRowHero
                                Wash { anchors.fill: parent }
                                Column {
                                    x: Theme.s6; anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - x - ansKind.width - Theme.s6 - Theme.s4
                                    Text { text: launcher.answer ? launcher.answer.text : ""; width: parent.width; elide: Text.ElideRight
                                        color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
                                        lineHeightMode: Text.FixedHeight; lineHeight: start.lhTitle; renderType: Theme.textCrisp }
                                    Text { text: launcher.answer ? launcher.answer.line : ""; width: parent.width; elide: Text.ElideRight
                                        color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                        lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel; renderType: Theme.textCrisp }
                                }
                                Text { id: ansKind
                                    anchors { right: parent.right; rightMargin: Theme.s6; verticalCenter: parent.verticalCenter }
                                    text: launcher.answerCopied ? qsTr("Copied") : qsTr("Copy  ·  Enter")
                                    color: launcher.answerCopied ? Theme.ok : Theme.textDim
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                    lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel; renderType: Theme.textCrisp }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: launcher.copyAnswer() }
                            }
                        }

                        Repeater {
                            id: listRep
                            // D10: resultRows, never rosterApps: the moment `view` turns to "search", rosterApps can still
                            // hold the idle app list for one binding pass, and the list used to build (and throw away)
                            // a row for every app before the first frame. resultRows is [] until the rows are due.
                            model: (start.view === "search" && launcher.searching) ? launcher.resultRows : []
                            Column {
                                id: rw
                                required property var modelData
                                required property int index
                                // row 0 is the best match; every later group opens with its own label
                                readonly property bool labelled: index === 0 || (index === 1 && modelData.group !== "nomatch") || modelData.head === true
                                width: body.colW; spacing: 0
                                Item { width: 1; height: rw.index === 0 ? 0 : (rw.labelled ? Theme.s9 : Theme.s2) }
                                SecLabel {
                                    visible: rw.labelled
                                    label: rw.index === 0 ? (launcher.runMode ? qsTr("Run") : (rw.modelData.group === "nomatch" ? qsTr("No match") : qsTr("Best match"))) : start.groupWord(rw.modelData.group)
                                    // a count only where there is something to count: one row needs none
                                    count: (rw.index === 0 || start.groupCount(rw.modelData.group) < 2) ? ""
                                           : (start.groupCount(rw.modelData.group) + " " + qsTr("results"))
                                }
                                Item { visible: rw.labelled; width: 1; height: Theme.s4 }
                                AppRow {
                                    id: rwRow
                                    app: rw.modelData; hi: launcher.query
                                    kind: start.kindWord(rw.modelData)
                                    hint: rw.modelData.confirm === true ? (launcher.armedAct === "sleep" ? qsTr("Press Enter again to sleep")
                                                                                                         : (rw.index === 0 ? qsTr("Enter twice to sleep") : ""))
                                          : rw.modelData.sub ? (rw.index === 0 ? qsTr("Open  ·  Enter") + "  ·  " + rw.modelData.sub : rw.modelData.sub)
                                          : (rw.index === 0 ? (rw.modelData.kind === "run" ? qsTr("Run  ·  Enter")
                                                            : rw.modelData.kind === "action" ? qsTr("Do it  ·  Enter")
                                                            : rw.modelData.kind === "window" ? qsTr("Switch to it  ·  Enter")
                                                            : (rw.modelData.kind === "morefiles" || rw.modelData.kind === "web") ? qsTr("Search  ·  Enter") : ((rw.modelData.kind === "file" || rw.modelData.kind === "settings")
                                                            ? qsTr("Open  ·  Enter") : qsTr("Launch  ·  Enter"))) : "")
                                    rh: rw.index === 0 ? start.gramRowHero : (rw.modelData.sub ? start.gramRowRoomy : start.gramRowCompact)
                                    // Direction A's search frame: the Best match is NOT lit by default; it
                                    // lights only under the keyboard cursor (arrow keys), like every row.
                                    // Enter still opens it (launcher.acceptSearch -> resultRows[0]); its
                                    // hint line ("Launch · Enter") says so.
                                    hot: launcher.kbIs("list", rw.index)
                                    onActivated: launcher.launch(rw.modelData.exec)
                                    onContextRequested: function (pos) { launcher.openContextFor(rwRow, rw.modelData, pos); }
                                }
                            }
                        }

                        // empty state
                        Text {
                            visible: launcher.searching && launcher.painted && launcher.resultRows.length === 0 && launcher.answer === null
                            width: body.colW; wrapMode: Text.WordWrap
                            text: StartCalc.isDefineQuery(launcher.query)
                                  ? qsTr("There is no dictionary on this computer, so words cannot be looked up here. Press Enter to search everything installed.")
                                  : qsTr("Nothing matches “%1”. Press Enter to search everything installed.").arg(String(launcher.query).trim())
                            color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            lineHeightMode: Text.FixedHeight; lineHeight: Theme.lhBody; renderType: Theme.textCrisp
                        }
                    }
                }
            }

            // persistent footer row: account, Settings, Lock, Power
            Item {
                id: footer
                visible: start.view === "start"
                x: body.gut; width: body.colW; height: Theme.s10
                y: body.height - height - Theme.s8
                Rectangle { y: -Theme.s6; width: parent.width; height: 1; color: Theme.soften(Theme.lookSeam, Theme.aRule) }

                Item {
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Account settings")
                    Accessible.focusable: true
                    Accessible.onPressAction: launcher.openQmlSettings("account")
                    id: account
                    width: Theme.s10 + Theme.s4 + Math.max(nameText.implicitWidth, hostText.implicitWidth) + Theme.s4
                    height: parent.height
                    Wash { anchors.fill: parent; anchors.margins: -Theme.s2; lit: launcher.kbIs("foot", 0) }
                    HoverWash { anchors.fill: parent; anchors.margins: -Theme.s2; radius: Theme.r2
                        hovered: acctHov.hovered; pressed: acctTap.pressed }
                    CutRectFine { id: av; width: Theme.s10; height: Theme.s10; radius: Theme.s10 / 2; anchors.verticalCenter: parent.verticalCenter
                        gradTop: Theme.violetBody; gradMid: Qt.tint(Theme.violetBody, Theme.soften(Theme.violetDeep, Theme.aBorder)); gradFoot: Theme.violetDeep
                        borderWidth: 1; borderColor: Theme.soften(Theme.lookSeam, Theme.aStrong)
                        Text { anchors.centerIn: parent; visible: face.status !== Image.Ready
                            text: String(launcher.userName).charAt(0).toUpperCase(); color: start.ink5
                            font.family: Theme.fUi; font.weight: Font.DemiBold; font.pixelSize: Theme.tHead; renderType: Theme.textCrisp }
                    }
                    // the account picture, when there is one: the same ~/.face the Account page writes
                    Image {
                        id: face
                        anchors.fill: av
                        source: Sys.hasFace ? ("file://" + Sys.facePath) : ""
                        sourceSize.width: Math.round(Theme.s10 * start.dpr); sourceSize.height: Math.round(Theme.s10 * start.dpr)
                        fillMode: Image.PreserveAspectCrop; cache: false; visible: false
                    }
                    MultiEffect { anchors.fill: face; source: face; visible: face.status === Image.Ready
                        maskEnabled: true; maskSource: faceMask }
                    Item { id: faceMask; anchors.fill: face; layer.enabled: true; layer.textureSize: Theme.texSize(width, height); visible: false
                        Rectangle { anchors.fill: parent; radius: width / 2; color: "black" } }
                    Column { x: Theme.s10 + Theme.s4; anchors.verticalCenter: parent.verticalCenter
                        Text { id: nameText; text: launcher.userName; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                            lineHeightMode: Text.FixedHeight; lineHeight: Theme.lhBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                        Text { id: hostText; text: launcher.hostName; color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            lineHeightMode: Text.FixedHeight; lineHeight: start.lhLabel; renderType: Theme.textCrisp } }
                    HoverHandler { id: acctHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: acctTap; onTapped: launcher.openQmlSettings("account") }
                }

                Row {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s4
                    Repeater {
                        id: footRep
                        model: start.footActs
                        // ONE style for all three (owner polish): the same face, edge, size and a
                        // ring-less house glyph at the one small-tier size in Theme.textBase. Only
                        // Power is accented: its edge and glyph take the look's interactive accent.
                        // Hover / press are the shared HoverWash; the keyboard cursor lights the edge.
                        SmoothRect {
                            Accessible.role: Accessible.Button
                            Accessible.name: String(fb.modelData.label || fb.modelData.key)
                            Accessible.focusable: true
                            Accessible.onPressAction: start.footAct(fb.modelData.key)
                            id: fb
                            required property var modelData
                            required property int index
                            readonly property bool kb: launcher.kbIs("foot", index + 1)
                            readonly property bool hot: fb.kb || fbHov.hovered
                            readonly property bool accent: fb.modelData.key === "power"
                            width: Theme.s10; height: Theme.s10; radius: Theme.r2
                            color: Theme.soften(start.hot0, Theme.aFaint)
                            border.width: 1
                            border.color: fb.accent ? Theme.soften(Theme.copper, fb.kb ? 0.9 : 0.7)
                                                    : Theme.soften(fb.kb ? start.hot0 : Theme.lookSeam, Theme.aBorder)
                            HoverWash { anchors.fill: parent; radius: fb.radius
                                hovered: fbHov.hovered; pressed: fbTap.pressed }
                            FocusRing { anchors.fill: parent; anchors.margins: -Theme.s1; radius: Theme.r2 + Theme.s1; active: fb.kb }
                            SetGlyph { anchors.centerIn: parent
                                name: fb.modelData.key === "settings" ? "gear" : (fb.modelData.key === "lock" ? "lock" : "power")
                                size: Theme.iconSmallMax
                                color: fb.accent ? Theme.copperGlow : Theme.textBase
                                // the drawn lock is two-tone (its keyhole takes SetGlyph's accent):
                                // only Power is accented, so the keyhole is ink as well
                                accent: Theme.textBase }
                            // no mystery icons: every button names itself on hover and under the keyboard cursor
                            Rectangle {
                                visible: fb.hot
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.top; anchors.bottomMargin: Theme.s4
                                width: tipText.implicitWidth + 2 * Theme.s4; height: start.lhLabel + Theme.s2
                                radius: Theme.r1; antialiasing: true
                                color: Theme.elevated
                                border.width: 1; border.color: Theme.soften(Theme.lookSeam, Theme.aBorder)
                                Text { id: tipText; anchors.centerIn: parent; text: fb.modelData.label; color: Theme.text
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                            }
                            HoverHandler { id: fbHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: fbTap; onTapped: start.footAct(fb.modelData.key) }
                        }
                    }
                }
            }

            // while an app is held outside the card: say what letting go will do
            Rectangle {
                visible: start.dragHint !== ""
                z: 30
                anchors.horizontalCenter: parent.horizontalCenter
                y: body.height - height - Theme.s8
                width: hintText.implicitWidth + 2 * Theme.s6; height: Theme.s10
                radius: Theme.r2; antialiasing: true
                color: Theme.elevated
                border.width: 1; border.color: Theme.soften(start.hot0, Theme.aBorder)
                Text { id: hintText; anchors.centerIn: parent; text: start.dragHint; color: Theme.text
                    font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
            }

            // fade where the column continues to scroll
            CutRectFine {
                x: body.gut; y: viewport.y + viewport.height - Theme.s10; width: body.colW; height: Theme.s10
                readonly property var fl: start.view === "search" ? dListScroll : (launcher.alphaMode ? dAlphaScroll : dGridScroll)
                visible: start.view !== "start" && fl.contentHeight > fl.height + 4
                         && fl.contentY < fl.contentHeight - fl.height - 4
                radius: 0
                gradTop: Theme.soften(Theme.void_, Theme.aClear); gradMid: Theme.soften(Theme.void_, Theme.aRim); gradFoot: Theme.soften(Theme.void_, Theme.aBorder)
            }
        }
    }

    // the rim light over the whole card
    GlassMaterial {
        anchors.fill: parent
        focused: start.open
        driftOffset: 0.0
        paneScreenX: start.paneScreenX; paneScreenY: start.paneScreenY
        screenW: start.screenW; screenH: start.screenH
        radiusTL: Theme.r3; radiusTR: Theme.r3; radiusBR: Theme.r3; radiusBL: Theme.r3
    }
}
