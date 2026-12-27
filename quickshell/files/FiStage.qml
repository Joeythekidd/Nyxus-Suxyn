pragma ComponentBehavior: Bound
import ".."
import QtQuick

// FiStage (T-0147, T-0218): what a Files pane opens on: one row of the Control Board's cards on the pane's columns, each
// told by its name in the line (FiCard):
//   the folder      its own picture, how many things are in it, large, and when the last of them changed. With something
//                   chosen, how many and how big that is instead
//   what is in it   the kinds of things in the listing on screen (folders, pictures, music, code ...), each with its
//                   picture and count, over one line cut in those shares. A kind is a button: it chooses all of its kind
//   its drive       the drive's picture, the room left, large, how full it is as the system's meter, and ONE line about it:
//                   what is wrong first (nearly full, read-only, a slow link), else its size and the speed its USB link
//                   really runs at
// Everything is what the pane and the window have already read (the listing, the drive's figures, the kernel's link
// speed): nothing is read for the stage, nothing moves, nothing is invented. A virtual place (Recent, Starred, the
// Trash, a search) has no drive of its own and shows none; a folder that cannot be read shows a dash and its drive, and
// the well under it says why. It has ONE height in every state, so what stands under it never jumps.
Item {
    id: st
    required property var files          // the Files window
    required property var pane           // the pane this stage heads
    property bool compact: false

    readonly property var here: st.pane.crumbs.length > 0 ? st.pane.crumbs[st.pane.crumbs.length - 1] : ({ "label": "", "path": "" })
    readonly property bool gone: st.pane.loadError.length > 0 && !st.pane.searchMode       // this folder could not be read
    readonly property var drive: !st.pane.virtualView && (st.pane.usedFrac >= 0 || st.gone) ? st.files.driveOf(st.pane.currentPath) : null
    // the listing carries its drive's figures; a folder that cannot be read has none, but the window knows the drive it stands on
    readonly property real usedFrac: st.pane.usedFrac >= 0 ? st.pane.usedFrac : st.drive && st.drive.usedFrac !== undefined ? Number(st.drive.usedFrac) : -1
    readonly property string freeText: st.pane.freeText.length ? st.pane.freeText : st.drive ? String(st.drive.freeText || "") : ""
    readonly property bool hasDrive: st.drive !== null && st.usedFrac >= 0
    readonly property real speed: st.drive ? st.files.linkSpeed(st.drive) : 0
    readonly property bool nearlyFull: st.hasDrive && st.usedFrac > 0.9
    readonly property bool readOnly: st.files.roPane(st.pane)              // this folder cannot be written to
    readonly property bool driveRo: st.hasDrive && st.files.roDrive(st.pane.currentPath)   // the drive is mounted read-only
    readonly property bool slowLink: st.speed > 0 && st.speed <= 480

    // the place's own picture: Home, a home folder by its name, the Trash (full or empty), Recent, Starred, a folder
    readonly property string placeArt: st.pane.searchMode ? ""
        : st.pane.inTrash ? (st.pane.shown.length > 0 ? "user-trash-full" : "user-trash")
        : st.pane.inRecent ? "folder-recent" : st.pane.inStarred ? "folder-starred"
        : st.pane.currentPath === st.files.homePath ? "user-home"
        : st.pane.currentPath === "/" ? "drive-harddisk"
        : st.drive && st.drive.path === st.pane.currentPath ? st.files.driveArt(st.drive)
        : LookIcons.entryName({ "dir": true, "path": st.pane.currentPath })
    readonly property string placeGlyph: st.pane.searchMode ? "search" : st.pane.inTrash ? "trash" : st.pane.inRecent ? "clock" : st.pane.inStarred ? "star" : st.here.icon || "folder"

    // ── the listing on screen, counted in one pass over the rows the pane already holds ──
    function kindOf(e: var): string { return e.dir ? "folder" : st.files.kindArt[e.kind] !== undefined ? String(e.kind) : "other"; }
    readonly property var tally: {
        var L = st.pane.shown, by = {}, t = { "folders": 0, "files": 0, "bytes": 0, "last": "", "kinds": [] }, i, e, k;
        for (i = 0; i < L.length; i++) {
            e = L[i];
            if (e.dir) t.folders++; else { t.files++; t.bytes += Number(e.size) || 0; }
            if (e.mtimeText > t.last) t.last = e.mtimeText;            // "2026-12-24 16:00": the later one sorts higher
            k = st.kindOf(e);
            by[k] = (by[k] || 0) + 1;
        }
        for (k in by) t.kinds.push({ "kind": k, "n": by[k], "icon": k === "other" ? "" : st.files.kindArt[k] });
        t.kinds.sort(function (a, b) { return b.n - a.n || (a.kind < b.kind ? -1 : 1); });
        return t;
    }
    // the first `n` kinds, the rest together as "Other" (which has no picture)
    function firstKinds(n: int): var {
        var all = st.tally.kinds, out = [], rest = 0;
        for (let i = 0; i < all.length; i++) {
            if (all[i].kind !== "other" && out.length < n) out.push(all[i]);
            else rest += all[i].n;
        }
        if (rest > 0) out.push({ "kind": "other", "n": rest, "icon": "" });
        return out;
    }
    // as many kinds side by side as the card has room for, in the words of the language on screen: five at the most
    readonly property int kindMark: 22
    readonly property int kindGap: Theme.s1                 // between two of them, each with a margin of s2 of its own
    function wide(list: var): real {
        var w = -2 * Theme.s2;
        for (let i = 0; wordM.height > 0 && countM.height > 0 && i < list.length; i++)     // `height`: measured again when the text size changes
            w += 2 * Theme.s2 + st.kindMark + Theme.s3 + Math.ceil(Math.max(wordM.advanceWidth(st.files.kindWord(list[i].kind)), countM.advanceWidth(String(list[i].n)))) + (i > 0 ? st.kindGap : 0);
        return w;
    }
    readonly property var makeup: {
        var room = held.width - 2 * held.pad, n = Math.min(5, st.tally.kinds.length);
        while (n > 1 && st.wide(st.firstKinds(n)) > room) n--;
        return st.firstKinds(n);
    }
    FontMetrics { id: wordM; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
    FontMetrics { id: countM; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.typePx(st.compact ? 16 : 20) }
    FontMetrics { id: lineM; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
    // a kind, pressed: all of that kind are chosen (pressed again, let go)
    function chooseKind(k: string): void {
        var named = {}, out = [], L = st.pane.shown, i;
        for (i = 0; i < st.makeup.length; i++) named[st.makeup[i].kind] = true;
        for (i = 0; i < L.length; i++) {
            const it = st.kindOf(L[i]);
            if (it === k || (k === "other" && !named[it])) out.push(L[i].path);
        }
        st.pane.chooseAll(out);
    }

    // ── the folder in figures ──
    // "8 items" as the figure and what it counts, in the language's own words
    function bits(s: string): var { var m = /^(\d[\d.,]*)\s+(.+)$/.exec(s); return m ? [m[1], m[2]] : ["", s]; }
    function items(n: int): string { return n === 1 ? qsTr("1 item") : qsTr("%1 items").arg(n); }
    readonly property int chosen: st.pane.selPaths.length
    readonly property bool reading: st.pane.listing && st.pane.entries.length === 0 && st.pane.folderCount + st.pane.fileCount === 0
    // a search with nothing typed yet has no results to count: the folder's own list is still on screen and is what is counted, or
    // nothing is listed and there is no reading
    readonly property bool unasked: st.pane.searchMode && !st.pane.found
    readonly property bool blank: st.gone || (st.unasked && st.pane.shown.length === 0)
    readonly property bool filtered: !st.pane.searchMode && st.pane.filter.trim().length > 0
    readonly property var count: st.blank ? ["—", ""]
        : st.reading ? ["", ""]
        : st.chosen > 0 ? st.bits(qsTr("%1 selected").arg(st.chosen))
        : st.filtered ? st.bits(qsTr("%1 shown").arg(st.pane.shown.length))
        : st.bits(st.pane.counted(st.pane.shown.length))
    readonly property string sub: {
        if (st.blank) return "";
        if (st.reading) return qsTr("Reading this folder…");
        if (st.chosen > 0) return qsTr("of %1").arg(st.items(st.pane.shown.length)) + (st.pane.selBytes > 0 ? "  ·  " + st.files.fmtBytes(st.pane.selBytes) : "");
        if (st.filtered) return qsTr("of %1").arg(st.items(st.pane.entries.length));
        var t = st.tally, out = [];
        if (t.folders > 0) out.push(t.folders === 1 ? qsTr("1 folder") : qsTr("%1 folders").arg(t.folders));
        if (t.files > 0) out.push(t.files === 1 ? qsTr("1 file") : qsTr("%1 files").arg(t.files));
        if (!out.length && st.pane.searching) return qsTr("Searching…");
        if (!out.length && st.pane.hiddenCount > 0 && !st.files.showHidden) return qsTr("%1 hidden").arg(st.pane.hiddenCount);
        return out.join("  ·  ");
    }

    // ── its drive ──
    // the one line about the drive: what is wrong first and what to do about it, else what it is
    readonly property string driveWrongText: !st.drive ? ""
        : st.nearlyFull ? qsTr("Nearly full: %1% used.").arg(Math.round(st.usedFrac * 100))
        : st.driveRo ? qsTr("Read-only.")
        : st.slowLink ? (st.driveName.length ? qsTr("%1 runs at %2 speed.").arg(st.driveName).arg(st.files.speedName(st.speed))
                                             : qsTr("This drive runs at %1 speed.").arg(st.files.speedName(st.speed))) : ""
    readonly property string driveFix: !st.drive ? ""
        : st.nearlyFull ? qsTr("Empty the Trash or move files off it.")
        : st.driveRo ? qsTr("Nothing can be saved or changed here.")
        : st.slowLink ? qsTr("If the drive and its cable are USB 3, a blue port is faster.") : ""
    readonly property string driveLine: {
        if (!st.drive) return "";
        if (st.driveWrong) return st.compact ? st.driveWrongText : st.driveWrongText + " " + st.driveFix;
        var parts = st.drive.sizeText ? [qsTr("of %1").arg(st.drive.sizeText)] : [];
        if (st.speed > 0) parts.push(st.files.speedName(st.speed) + " \u00b7 " + st.files.speedText(st.speed));
        else if (st.drive.removable === true && st.files.linksRead) parts.push(qsTr("not on USB: no link speed to read"));
        return parts.join("  \u00b7  ");
    }
    readonly property string driveName: !st.drive ? "" : st.drive.kind === "root" ? qsTr("Computer") : String(st.drive.label || "")
    readonly property bool driveWrong: st.nearlyFull || st.driveRo || st.slowLink
    readonly property string driveUsed: qsTr("%1% used").arg(Math.round(st.usedFrac * 100))
    readonly property var room: st.bits(qsTr("%1 free").arg(st.freeText.replace(/ free$/, "")))

    // ── the row of cards ──
    readonly property int cols: st.width >= 720 ? 3 : 2
    readonly property bool showHeld: st.tally.kinds.length > 0 && !st.gone && (st.cols === 3 || !st.hasDrive)
    readonly property int heldSpan: st.hasDrive ? 1 : st.cols - 1
    // The body is as high as the fullest card needs: the room left, two lines about the drive, the meter. The two cards with a
    // line at their foot are level: their readings stand on one base line (`base`), what they count on another (`subBase`), both
    // from the top of the body. The folder's card has no line at its foot, so its reading stands in the middle, beside its picture
    readonly property int lines: st.compact ? 1 : 2
    readonly property int air: st.lines > 1 && driveSub.lineCount < 2 ? Theme.s3 : 0        // the second line's room, while there is none
    readonly property int base: Theme.s1 + st.air + roomFig.implicitHeight
    readonly property int subBase: st.base + (st.compact ? Theme.s2 : Theme.s3) + Math.ceil(wordM.ascent)
    readonly property int bodyNeed: st.subBase - st.air + Math.ceil(lineM.descent) + (st.lines - 1) * Math.ceil(lineM.height) + Theme.s2 + 4
    implicitWidth: 420
    implicitHeight: Theme.up4(Theme.lhLabel + Theme.s3 + st.bodyNeed + Theme.s5)

    Accessible.role: Accessible.Grouping
    Accessible.name: st.here.label + ", " + st.count.join(" ").trim() + (st.sub.length ? ", " + st.sub : "")
        + (st.hasDrive ? ". " + st.driveName + ", " + st.room.join(" ").trim() + ", " + st.driveUsed + ". " + (st.driveWrong ? st.driveWrongText + " " + st.driveFix : st.driveLine) : "")

    // a large reading and what it counts, on one base line. It is placed by its ink: its top is the item's top, its foot the item's foot
    component Figure: Item {
        id: fg
        property string figure: ""
        property string unit: ""
        property int px: Theme.tDisplay
        property bool blank: false                       // there is no reading: the dash is a quiet mark, not a figure
        implicitHeight: Math.ceil(-digit.tightBoundingRect.y)
        height: fg.implicitHeight
        TextMetrics { id: digit; font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: fg.px; font.weight: Theme.swaHeroW(Font.DemiBold); text: "0" }
        Text {
            id: fig
            x: -Math.round(digit.tightBoundingRect.x)
            y: fg.implicitHeight - fig.baselineOffset
            text: fg.figure; textFormat: Text.PlainText; renderType: Theme.textCrisp
            color: fg.blank ? FaceKit.instMuted : Theme.swaText
            font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: fg.blank ? Theme.tTitle : fg.px; font.weight: Theme.swaHeroW(Font.DemiBold)
        }
        Text {
            id: unit
            x: fg.figure.length ? fig.x + Math.ceil(fig.contentWidth) + Theme.s3 : 0
            y: fg.implicitHeight - unit.baselineOffset
            width: Math.max(0, fg.width - unit.x)
            text: fg.unit; textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight
            color: FaceKit.instMuted
            font.family: Theme.fUi; font.pixelSize: Theme.tBody
        }
    }

    // ── the folder ──
    FiCard {
        id: placeCard
        cols: st.cols
        span: st.cols - (held.visible ? held.span : 0) - (st.hasDrive ? 1 : 0)
        title: st.pane.placeName
        note: st.readOnly ? qsTr("Read-only") : st.tally.last.length ? st.pane.dateWord + " " + st.tally.last : ""
        shorter: st.readOnly || !st.tally.last.length ? [] : [st.tally.last, st.tally.last.slice(0, 10)]
        OwnKit.Mark {
            id: placeMark
            y: Math.round((placeCard.bodyH - placeMark.size) / 2)
            width: placeMark.size; height: placeMark.size
            size: st.compact ? 48 : 60
            icon: st.placeArt
            glyph: st.placeGlyph
            glow: 0
        }
        Figure {
            id: many
            x: placeMark.size + Theme.s6
            y: Math.round((placeCard.bodyH - many.implicitHeight - (st.compact ? Theme.s3 : Theme.s4) - (st.sub.length ? placeSub.implicitHeight : 0)) / 2)
            width: Math.max(0, parent.width - many.x)
            figure: st.count[0]; unit: st.count[1]
            px: Theme.typePx(st.compact ? 34 : 46)
            blank: st.blank
        }
        Text {
            id: placeSub
            x: many.x
            y: many.y + many.implicitHeight + (st.compact ? Theme.s3 : Theme.s4)
            width: many.width
            text: st.sub; textFormat: Text.PlainText; renderType: Theme.textCrisp; elide: Text.ElideRight; maximumLineCount: 1
            color: FaceKit.instMuted
            font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.features: Theme.swaTnum
        }
    }

    // ── what is in it ──
    FiCard {
        id: held
        visible: st.showHeld
        cols: st.cols
        col: 1
        span: st.heldSpan
        title: qsTr("What is in it")
        note: st.tally.bytes > 0 ? st.files.fmtBytes(st.tally.bytes) : ""
        Accessible.role: Accessible.List
        Accessible.name: qsTr("What is in it")
        Row {
            id: kinds
            readonly property int ink: Math.ceil(-countDigit.tightBoundingRect.y)
            x: -Theme.s2
            y: st.base - kinds.ink - Theme.s2
            spacing: st.kindGap
            TextMetrics { id: countDigit; font: countM.font; text: "0" }
            Repeater {
                model: st.showHeld ? st.makeup : []
                Item {
                    id: cell
                    required property var modelData
                    readonly property bool lit: cellHov.hovered || cell.activeFocus
                    implicitWidth: 2 * Theme.s2 + st.kindMark + Theme.s3 + Math.ceil(Math.max(cellN.implicitWidth, cellWord.implicitWidth))
                    implicitHeight: st.subBase + Math.ceil(wordM.descent) - kinds.y + Theme.s1
                    // the keyboard: a stop of the stage (FiBody walks them)
                    readonly property string tabPart: "kinds"
                    readonly property bool tabHome: false
                    activeFocusOnTab: cell.activeFocus || (!st.files.sheet.length && !st.files.previewPath.length)
                    Keys.forwardTo: [st.pane.desk]
                    Accessible.role: Accessible.Button
                    Accessible.name: st.files.kindWord(cell.modelData.kind) + ": " + cell.modelData.n
                    Accessible.focusable: true
                    Accessible.onPressAction: cell.press()
                    function press() { st.chooseKind(cell.modelData.kind); }
                    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: cellHov.hovered; pressed: cellTap.pressed }
                    FocusRing { anchors.fill: parent; radius: Theme.r1; active: cell.activeFocus }
                    OwnKit.Mark {
                        x: Theme.s2
                        y: Math.round((cell.height - st.kindMark) / 2)
                        size: st.kindMark
                        width: st.kindMark; height: st.kindMark
                        icon: cell.modelData.icon
                        glyph: "file"
                        glow: 0
                    }
                    Text {
                        id: cellN
                        x: Theme.s2 + st.kindMark + Theme.s3
                        y: Math.round(st.base - kinds.y - cellN.baselineOffset)
                        text: String(cell.modelData.n); textFormat: Text.PlainText; renderType: Theme.textCrisp
                        color: Theme.swaText
                        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: countM.font.pixelSize; font.weight: Theme.swaHeroW(Font.DemiBold)
                    }
                    Text {
                        id: cellWord
                        x: cellN.x
                        y: Math.round(st.subBase - kinds.y - cellWord.baselineOffset)
                        text: st.files.kindWord(cell.modelData.kind); textFormat: Text.PlainText; renderType: Theme.textCrisp
                        color: cell.lit ? Theme.swaText : FaceKit.instMuted
                        font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    }
                    HoverHandler { id: cellHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: cellTap; onTapped: cell.press() }
                }
            }
        }
        OwnKit.Share {
            id: share
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 4
            thick: 4
            metered: true
            parts: st.showHeld ? st.makeup : []
        }
    }

    // ── its drive ──
    FiCard {
        id: driveCard
        visible: st.hasDrive
        cols: st.cols
        col: st.cols - 1
        title: st.driveName.length ? st.driveName : qsTr("Drive")
        note: st.driveUsed
        noteColor: st.nearlyFull ? Theme.lmBad : FaceKit.instMuted
        level: st.nearlyFull ? 2 : st.slowLink ? 1 : 0
        OwnKit.Mark {
            id: driveMark
            size: st.compact ? 28 : 36
            y: Math.max(0, Math.round((st.subBase + Theme.s1 - driveMark.size) / 2))
            width: driveMark.size; height: driveMark.size
            icon: st.drive ? st.files.driveArt(st.drive) : ""
            glyph: "disk"
            glow: 0
        }
        Figure {
            id: roomFig
            x: driveMark.size + Theme.s5
            y: st.base - roomFig.implicitHeight
            width: Math.max(0, parent.width - roomFig.x)
            figure: st.room[0]
            unit: st.room[1]
            px: Theme.typePx(st.compact ? 24 : 32)
        }
        Text {
            id: driveSub
            x: roomFig.x
            y: Math.round(st.subBase - driveSub.baselineOffset)
            width: roomFig.width
            text: st.driveLine; textFormat: Text.PlainText; renderType: Theme.textCrisp
            wrapMode: st.lines > 1 ? Text.WordWrap : Text.NoWrap; maximumLineCount: st.lines; elide: Text.ElideRight
            color: st.driveWrong ? Theme.swaText : FaceKit.instMuted
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.features: Theme.swaTnum
        }
        MbBar { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 4; trackH: 4; value: Math.max(0, st.usedFrac); full: st.nearlyFull; meter: true }
    }
}
