pragma ComponentBehavior: Bound
// Nyxus Suxyn — READER · the book stage (EPUB, plain text, Markdown).
//
// A book is reflowed, not pictured: each chapter is Qt rich text in a read-only TextEdit set in the
// reader's chosen face, size, spacing, width and page colour (ReaderPalette.js). Three layouts, as
// Apple Books and Foliate have them:
//   scroll   the chapter as one column; past its end the next chapter follows
//   paged    a page at a time; page breaks fall BETWEEN lines (never a half-cut line)
//   spread   two pages side by side
// Positions are character offsets in the chapter, so a bookmark, a highlight or "where I stopped"
// survives any change of font, size or window.
import Quickshell
import Quickshell.Io
import QtQuick
import "ReaderPalette.js" as Pal

Item {
    id: fv

    // ── inputs ─────────────────────────────────────────────────────────────────────────────────
    property string io: ""
    property string path: ""
    property var chapters: []
    property var prefs: ({})
    property var highlights: []
    property int hlRev: 0
    property string findQuery: ""
    property bool findCase: false
    property var hits: []               // [{ch, nth}]
    property int hitAt: -1

    // ── outputs ────────────────────────────────────────────────────────────────────────────────
    property int ch: -1                 // the chapter on show
    property int off: 0                 // the character at the top of the view
    readonly property real chFrac: fv.len > 0 ? fv.off / fv.len : 0
    readonly property int len: left.item ? left.item.edit.length : 0
    property int pageIdx: 0             // paged / spread
    property var tops: [0]
    readonly property int pageCount: fv.tops.length
    // scrolled to the foot of the last chapter. `off` is the character at the TOP of the view, so it never says so itself (T-0276)
    readonly property bool atFoot: {
        var f = scroller.item as Flickable;
        return !fv.paged && f !== null && f.height > 0 && !fv.loading && fv.pending === null && fv.len > 0
            && fv.ch >= 0 && fv.ch === fv.chapters.length - 1 && f.contentY >= f.contentHeight - f.height - 1;
    }
    onAtFootChanged: if (fv.atFoot) fv.moved()
    readonly property bool paged: fv.layout !== "scroll"
    property bool loading: false
    property string error: ""
    signal moved()                      // the reading position changed
    signal contextAt(real gx, real gy, var info)
    signal highlightTapped(var h, real gx, real gy)
    signal externalLink(string url)
    signal focusWanted()
    signal selectionDone(real gx, real gy)

    // ── look ───────────────────────────────────────────────────────────────────────────────────
    readonly property var th: Pal.themes[fv.prefs.theme] || Pal.themes.paper
    readonly property string layout: fv.prefs.layout || "scroll"
    readonly property string family: (Pal.fonts[fv.prefs.font] || Pal.fonts.serif).family
    readonly property int fs: Math.max(11, Math.min(40, fv.prefs.size || 19))
    readonly property real lineH: Math.max(1.0, Math.min(2.6, fv.prefs.line || 1.6))
    readonly property int sideM: Math.round(Theme.s9 * (fv.prefs.margin === undefined ? 1 : fv.prefs.margin))
    readonly property int headH: fv.paged ? 34 : 0
    readonly property int footH: fv.paged ? 34 : 0
    readonly property int topPad: fv.paged ? Theme.s6 + fv.headH : Theme.s9
    readonly property int botPad: fv.paged ? Theme.s5 + fv.footH : Theme.s9
    readonly property real colW: {
        var want = Math.max(320, fv.prefs.width || 680);
        if (fv.layout === "spread")
            return Math.max(220, Math.min(want, (fv.width - 3 * fv.sideM) / 2));
        return Math.max(240, Math.min(want, fv.width - 2 * fv.sideM));
    }
    readonly property real pageH: Math.max(160, fv.height - fv.topPad - fv.botPad)

    // Qt's line-height % multiplies the face's own line height; the reader's "1.6" means 1.6 x the
    // type size (as CSS does), so convert with the face's real metrics
    FontMetrics { id: fm; font.family: fv.family; font.pixelSize: fv.fs }
    readonly property int lhPct: Math.max(80, Math.round(fv.lineH * fv.fs / Math.max(1, fm.height) * 100))
    function styled(raw) {
        var t = fv.th, f = fv.fs, lh = fv.lhPct, para = fv.prefs.paraSpace !== false;
        var css = "p{margin-top:0px;margin-bottom:" + (para ? Math.round(f * 0.75) : 0) + "px;line-height:" + lh + "%;"
                + (para ? "" : "text-indent:" + Math.round(f * 1.5) + "px;") + "}"
                + "div{line-height:" + lh + "%;}"
                + "li{line-height:" + lh + "%;margin-bottom:" + Math.round(f * 0.3) + "px;}"
                + "h1{font-size:" + Math.round(f * 1.75) + "px;margin-top:" + Math.round(f * 0.6) + "px;margin-bottom:" + Math.round(f * 0.9) + "px;line-height:125%;}"
                + "h2{font-size:" + Math.round(f * 1.45) + "px;margin-top:" + Math.round(f * 0.6) + "px;margin-bottom:" + Math.round(f * 0.8) + "px;line-height:125%;}"
                + "h3{font-size:" + Math.round(f * 1.2) + "px;margin-top:" + Math.round(f * 0.5) + "px;margin-bottom:" + Math.round(f * 0.6) + "px;}"
                + "h4,h5,h6{font-size:" + Math.round(f * 1.05) + "px;margin-bottom:" + Math.round(f * 0.4) + "px;}"
                + "a{color:" + t.link + ";text-decoration:none;}"
                + "blockquote{margin-left:" + Math.round(f * 1.2) + "px;margin-right:" + Math.round(f * 0.8) + "px;}"
                + "pre,code,tt,kbd{font-family:'" + Theme.fNum + "';font-size:" + Math.round(f * 0.82) + "px;}"
                + "th,td{padding:4px;}"
                + "sup,sub{font-size:" + Math.round(f * 0.7) + "px;}";
        var body = String(raw || "");
        if (fv.prefs.justify) body = body.split("<p>").join('<p align="justify">');
        var maxW = fv.colW, maxH = fv.paged ? fv.pageH * 0.92 : 100000;
        body = body.replace(/<img src="([^"]*)" width="(\d+)" height="(\d+)"\/>/g, function (m, s, w, h) {
            w = Number(w); h = Number(h);
            var k = Math.min(1, maxW / Math.max(1, w), maxH / Math.max(1, h));
            return '<img src="' + s + '" width="' + Math.round(w * k) + '" height="' + Math.round(h * k) + '"/>';
        });
        return "<html><head><style>" + css + "</style></head><body>" + body + "</body></html>";
    }

    // ── chapters ───────────────────────────────────────────────────────────────────────────────
    property var cache: ({})            // n -> raw html
    property var pending: null          // {ch, off, end, anchor, nth}
    property string raw: ""
    readonly property string shown: fv.raw.length ? fv.styled(fv.raw) : ""
    function go(n, off, opts) {
        if (!fv.chapters.length) return;
        n = Math.max(0, Math.min(n, fv.chapters.length - 1));
        var o = opts || {};
        fv.pending = { ch: n, off: Math.max(0, off || 0), end: !!o.end, anchor: o.anchor || "", nth: o.nth === undefined ? -1 : o.nth };
        if (n === fv.ch && fv.raw.length) { Qt.callLater(fv.applyPending); return; }
        if (fv.cache[n] !== undefined) { fv.setChapter(n, fv.cache[n]); return; }
        fv.fetch(n);
    }
    function fetch(n) {
        fv.loading = true;
        chapterProc.n = n;
        chapterProc.command = ["python3", fv.io, "chapter", fv.path, String(n)];
        chapterProc.running = false;
        chapterProc.running = true;
    }
    function setChapter(n, html) {
        fv.ch = n;
        fv.raw = html;
        fv.loading = false;
        fv.pageIdx = 0;
        Qt.callLater(fv.relayout);
        // the next chapter is fetched ahead so turning into it is instant
        if (n + 1 < fv.chapters.length && fv.cache[n + 1] === undefined) Qt.callLater(function () { fv.prefetch(n + 1); });
    }
    function prefetch(n) {
        if (prefetchProc.running || fv.cache[n] !== undefined) return;
        prefetchProc.n = n;
        prefetchProc.command = ["python3", fv.io, "chapter", fv.path, String(n)];
        prefetchProc.running = true;
    }
    Process {
        id: chapterProc
        property int n: 0
        stdout: StdioCollector {
            onStreamFinished: {
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false }; }
                if (!j.ok) { fv.loading = false; fv.error = j.error || qsTr("This part of the book could not be shown."); return; }
                fv.error = "";
                fv.cache[chapterProc.n] = j.html;
                if (fv.pending && fv.pending.ch === chapterProc.n) fv.setChapter(chapterProc.n, j.html);
            }
        }
    }
    Process {
        id: prefetchProc
        property int n: 0
        stdout: StdioCollector {
            onStreamFinished: {
                try { var j = JSON.parse(String(this.text)); if (j.ok) fv.cache[prefetchProc.n] = j.html; } catch (e) { }
            }
        }
    }
    onPathChanged: { fv.cache = ({}); fv.raw = ""; fv.ch = -1; fv.tops = [0]; }

    // ── layout: page breaks between lines ───────────────────────────────────────────────────────
    Timer { id: relayoutT; interval: 60; onTriggered: fv.relayout() }
    property bool relaying: false
    function relayout() {
        var te = left.item ? left.item.edit : null;
        if (!te) return;
        var keep = fv.pending ? -1 : fv.off;
        if (fv.paged) {
            var H = fv.pageH, top = 0, total = te.contentHeight, tops = [0], guard = 0;
            while (top + H < total - 2 && guard++ < 6000) {
                var y = top + H;
                var r = te.positionToRectangle(te.positionAt(2, y));
                var next = (r.y < y && r.y + r.height > y) ? r.y : y;
                if (next <= top + 8) next = y;              // a picture taller than a page is cut
                tops.push(next);
                top = next;
            }
            fv.tops = tops;
        } else {
            fv.tops = [0];
        }
        fv.layoutRev++;
        if (fv.pending) fv.applyPending();
        else if (fv.footed && !fv.paged && scroller.item) fv.toFoot();      // a new size or type: the foot stays the foot (T-0276)
        else if (keep >= 0) fv.showOffset(keep);
    }
    property int layoutRev: 0
    function pageOfY(y) {
        var k = 0;
        for (var i = 0; i < fv.tops.length; i++) if (fv.tops[i] <= y + 1) k = i;
        return k;
    }
    function showOffset(o) {
        var te = left.item ? left.item.edit : null;
        if (!te) return;
        o = Math.max(0, Math.min(o, te.length));
        var y = te.positionToRectangle(o).y;
        if (fv.paged) {
            var k = fv.pageOfY(y);
            if (fv.layout === "spread") k -= k % 2;
            fv.pageIdx = k;
        } else if (scroller.item) {
            var fl = scroller.item;
            fl.contentY = Math.max(0, Math.min(y + fv.topPad - Theme.s6, Math.max(0, fl.contentHeight - fl.height)));
        }
        fv.trackOff();
    }
    property bool footed: false         // scrolled down to the chapter's foot when the place was last taken
    function toFoot() { scroller.item.contentY = Math.max(0, scroller.item.contentHeight - scroller.item.height); fv.trackOff(); }
    function applyPending() {
        var p = fv.pending;
        if (!p || p.ch !== fv.ch) return;
        fv.pending = null;
        var te = left.item ? left.item.edit : null;
        if (!te) return;
        var o = p.off;
        if (p.anchor && p.anchor.length) {
            var at = fv.plainLower().indexOf(fv.normQ(p.anchor).toLowerCase());
            if (at >= 0) o = at;
        }
        if (p.nth >= 0 && fv.findQuery.length) {
            var ms = fv.matches();
            if (p.nth < ms.length) o = ms[p.nth][0];
        }
        if (p.end) {
            if (fv.paged) { fv.pageIdx = fv.layout === "spread" ? Math.max(0, fv.tops.length - 1 - ((fv.tops.length - 1) % 2)) : fv.tops.length - 1; fv.trackOff(); }
            else if (scroller.item) fv.toFoot();
            return;
        }
        if (p.nth >= 0 && !fv.paged && scroller.item) {
            // a find match sits a third of the way down, not on the top edge
            var y = te.positionToRectangle(o).y;
            scroller.item.contentY = Math.max(0, Math.min(y + fv.topPad - scroller.item.height / 3, Math.max(0, scroller.item.contentHeight - scroller.item.height)));
            fv.trackOff();
            return;
        }
        fv.showOffset(o);
    }
    // A smaller type shortens the page and pushes the view: that is no reading on. The place is kept until the page is laid out (T-0276).
    function viewMoved() { if (!relayoutT.running) fv.trackOff(); }
    function trackOff() {
        var te = left.item ? left.item.edit : null;
        if (!te) return;
        var f = fv.paged ? null : scroller.item as Flickable;
        fv.footed = f !== null && f.contentY > 1 && f.contentY >= f.contentHeight - f.height - 1;
        var y = fv.paged ? (fv.tops[fv.pageIdx] || 0) + 2
                         : (scroller.item ? Math.max(0, scroller.item.contentY - fv.topPad + 2) : 0);
        var o = te.positionAt(2, y);
        if (o !== fv.off) fv.off = o;
        fv.moved();
    }
    onPageIdxChanged: Qt.callLater(fv.trackOff)
    onShownChanged: relayoutT.restart()
    onColWChanged: relayoutT.restart()
    onPageHChanged: relayoutT.restart()
    onLayoutChanged: relayoutT.restart()

    // ── turning ─────────────────────────────────────────────────────────────────────────────────
    readonly property int step: fv.layout === "spread" ? 2 : 1
    function next() {
        if (fv.paged) {
            if (fv.pageIdx + fv.step < fv.tops.length) fv.pageIdx += fv.step;
            else if (fv.ch + 1 < fv.chapters.length) fv.go(fv.ch + 1, 0);
        } else fv.scrollBy(Math.max(80, (scroller.item ? scroller.item.height : 400) - fv.fs * fv.lineH * 1.6));
    }
    function prev() {
        if (fv.paged) {
            if (fv.pageIdx - fv.step >= 0) fv.pageIdx -= fv.step;
            else if (fv.pageIdx > 0) fv.pageIdx = 0;
            else if (fv.ch > 0) fv.go(fv.ch - 1, 0, { end: true });
        } else fv.scrollBy(-Math.max(80, (scroller.item ? scroller.item.height : 400) - fv.fs * fv.lineH * 1.6));
    }
    property bool edgeArmed: false
    function scrollBy(dy) {
        if (fv.paged) { if (dy > 0) fv.next(); else fv.prev(); return; }
        var fl = scroller.item;
        if (!fl) return;
        var maxY = Math.max(0, fl.contentHeight - fl.height);
        if (dy > 0 && fl.contentY >= maxY - 1) { if (fv.ch + 1 < fv.chapters.length) fv.go(fv.ch + 1, 0); return; }
        if (dy < 0 && fl.contentY <= 1) { if (fv.ch > 0) fv.go(fv.ch - 1, 0, { end: true }); return; }
        fl.contentY = Math.max(0, Math.min(maxY, fl.contentY + dy));
        fv.trackOff();
    }
    function home() { fv.go(fv.ch, 0); }
    function end() { fv.go(fv.ch, 0, { end: true }); }

    // ── text ranges → boxes (highlights, find) ──────────────────────────────────────────────────
    function normQ(s) { return String(s || "").replace(/\s+/g, " ").trim(); }
    function plainLower() {
        var te = left.item ? left.item.edit : null;
        if (!te) return "";
        var t = te.getText(0, te.length).replace(/[\u2029\u2028\u00a0\n\t]/g, " ");
        return fv.findCase ? t : t.toLowerCase();
    }
    // every match of the find text in this chapter: [[start, end], ...]
    function matches() {
        var q = fv.normQ(fv.findQuery);
        if (!q.length) return [];
        if (!fv.findCase) q = q.toLowerCase();
        var hay = fv.plainLower(), out = [], at = hay.indexOf(q);
        while (at >= 0 && out.length < 2000) { out.push([at, at + q.length]); at = hay.indexOf(q, at + Math.max(1, q.length)); }
        return out;
    }
    function rangeRects(te, a, b) {
        var out = [], p = a, guard = 0;
        if (!te || b <= a) return out;
        while (p < b && guard++ < 400) {
            var r = te.positionToRectangle(p);
            var lineEnd = te.positionAt(te.width + 1000, r.y + r.height / 2);
            var e = Math.min(lineEnd, b);
            var re = te.positionToRectangle(e);
            var x1 = (e === lineEnd && e < b) ? Math.max(re.x, r.x + 4) : re.x;
            if (Math.abs(re.y - r.y) > 2) x1 = te.width;          // the end wrapped: to the line's end
            out.push([r.x, r.y, Math.max(2, x1 - r.x), r.height]);
            if (lineEnd <= p) break;
            p = lineEnd + 1;
            // skip the paragraph break itself
            while (p < b && te.positionToRectangle(p).y <= r.y + 1 && guard++ < 400) p++;
        }
        return out;
    }
    function highlightAtPos(pos) {
        for (var i = fv.highlights.length - 1; i >= 0; i--) {
            var h = fv.highlights[i];
            if (h.ch === fv.ch && pos >= h.start && pos < h.end) return h;
        }
        return null;
    }
    readonly property var chMatches: { fv.layoutRev; fv.findQuery; fv.findCase; fv.raw; return fv.findQuery.length ? fv.matches() : []; }
    // the current find match in this chapter (index into chMatches), or -1
    readonly property int nowMatch: {
        if (fv.hitAt < 0 || fv.hitAt >= fv.hits.length) return -1;
        var h = fv.hits[fv.hitAt];
        return h.ch === fv.ch ? h.nth : -1;
    }

    // ── selection ───────────────────────────────────────────────────────────────────────────────
    property Item selEdit: null
    readonly property string selText: fv.selEdit ? fv.selEdit.selectedText : ""
    readonly property bool hasSel: fv.selText.length > 0
    function clearSel() {
        if (left.item) left.item.edit.deselect();
        if (right.item) right.item.edit.deselect();
        fv.selEdit = null;
    }
    function selectAll() {
        var te = left.item ? left.item.edit : null;
        if (!te) return;
        te.selectAll();
        fv.selEdit = te;
    }
    function editRef() { return left.item ? left.item.edit : null; }
    // the words at a place in the chapter (a bookmark's snippet)
    function textAt(o, n) {
        var te = left.item ? left.item.edit : null;
        if (!te) return "";
        return te.getText(Math.max(0, o), Math.min(te.length, o + n)).replace(/[\u2029\u2028\ufffc\s]+/g, " ").trim();
    }
    function selRange() { return fv.selEdit ? [fv.selEdit.selectionStart, fv.selEdit.selectionEnd] : [-1, -1]; }
    // a highlight covers whole words, as a reader's marker does: a drag that starts or ends inside a
    // word takes the whole word
    function wordRange(a, b) {
        var te = fv.selEdit || (left.item ? left.item.edit : null);
        if (!te || b <= a) return [a, b, ""];
        var isW = function (i) { return /[\w\u00C0-\u024F'’-]/.test(te.getText(i, i + 1)); };
        var g = 0;
        while (a > 0 && isW(a - 1) && isW(a) && g++ < 60) a--;
        g = 0;
        while (b < te.length && isW(b) && isW(b - 1) && g++ < 60) b++;
        return [a, b, te.getText(a, b).replace(/[\u2029\u2028]/g, "\n")];
    }

    // ── the page ────────────────────────────────────────────────────────────────────────────────
    Rectangle { anchors.fill: parent; color: fv.th.bg }

    // scroll layout: one column in a Flickable
    Loader {
        id: scroller
        anchors.fill: parent
        active: !fv.paged
        sourceComponent: Flickable {
            id: fl
            clip: true
            contentWidth: width
            contentHeight: fv.topPad + (left.item ? left.item.edit.contentHeight : 0) + endCap.height + fv.botPad
            boundsBehavior: Flickable.StopAtBounds
            onContentYChanged: Qt.callLater(fv.viewMoved)
            Item {
                id: holder
                x: Math.round((fl.width - fv.colW) / 2)
                y: fv.topPad
                width: fv.colW
                height: left.item ? left.item.edit.contentHeight : 0
                Component.onCompleted: fv.holderItem = holder
            }
            // the end of a chapter: what comes next
            Item {
                id: endCap
                x: Math.round((fl.width - fv.colW) / 2)
                y: fv.topPad + holder.height + Theme.s8
                width: fv.colW
                height: 96
                Rectangle { width: parent.width; height: 1; color: fv.th.rule }
                Text {
                    renderType: Theme.textCrisp
                    y: Theme.s6
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: fv.th.dim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    font.letterSpacing: Theme.trackLabel
                    textFormat: Text.PlainText
                    text: fv.ch + 1 < fv.chapters.length ? qsTr("NEXT") : qsTr("THE END")
                }
                Text {
                    renderType: Theme.textCrisp
                    id: nextName
                    y: Theme.s6 + 22
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    color: nm.containsMouse ? fv.th.link : fv.th.ink
                    font.family: fv.family
                    font.pixelSize: Math.round(fv.fs * 1.1)
                    textFormat: Text.PlainText
                    text: fv.ch + 1 < fv.chapters.length ? (fv.chapters[fv.ch + 1].title || qsTr("Next chapter")) + "  →"
                                                         : qsTr("You have finished this book.")
                    MouseArea {
                        id: nm
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: fv.ch + 1 < fv.chapters.length
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: fv.go(fv.ch + 1, 0)
                    }
                }
            }
        }
    }
    // past the bottom, the wheel carries on into the next chapter (and back); it passes through
    // to the Flickable otherwise
    MouseArea {
        anchors.fill: parent
        visible: !fv.paged
        acceptedButtons: Qt.NoButton
        property real acc: 0
        onWheel: function (e) {
            var fl = scroller.item;
            e.accepted = false;
            if (!fl) return;
            var maxY = Math.max(0, fl.contentHeight - fl.height);
            var down = e.angleDelta.y < 0;
            if ((down && fl.contentY >= maxY - 1) || (!down && fl.contentY <= 1)) {
                acc += Math.abs(e.angleDelta.y);
                if (acc > 360 && !turnGuard.running) { acc = 0; turnGuard.restart(); fv.scrollBy(down ? 1 : -1); }
                e.accepted = true;
            } else acc = 0;
        }
    }
    Timer { id: turnGuard; interval: 600 }
    ScrollRail {
        visible: scroller.item !== null
        flick: scroller.item ? scroller.item : dummyFlick
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
    }
    Flickable { id: dummyFlick; visible: false; width: 1; height: 1 }

    // paged / spread: page windows onto the same text
    Item {
        id: pageArea
        anchors.fill: parent
        visible: fv.paged
        readonly property real totalW: fv.layout === "spread" ? fv.colW * 2 + fv.sideM : fv.colW
        Item {
            id: leftWin
            x: Math.round((fv.width - pageArea.totalW) / 2)
            y: fv.topPad
            width: fv.colW
            height: fv.pageH
            clip: true
        }
        Item {
            id: rightWin
            visible: fv.layout === "spread"
            x: leftWin.x + fv.colW + fv.sideM
            y: fv.topPad
            width: fv.colW
            height: fv.pageH
            clip: true
        }
        // the gutter of a two-page spread
        Rectangle {
            visible: fv.layout === "spread"
            x: leftWin.x + fv.colW + fv.sideM / 2
            y: fv.topPad - Theme.s4
            width: 1
            height: fv.pageH + Theme.s8
            color: fv.th.rule
        }
        // running head: the chapter; foot: where in it
        Text {
            renderType: Theme.textCrisp
            x: leftWin.x
            y: Theme.s6
            width: pageArea.totalW
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideMiddle
            color: fv.th.dim
            font.family: fv.family
            font.pixelSize: Math.max(11, Math.round(fv.fs * 0.66))
            font.italic: true
            textFormat: Text.PlainText
            text: fv.ch >= 0 && fv.chapters[fv.ch] ? fv.chapters[fv.ch].title : ""
        }
        Text {
            renderType: Theme.textCrisp
            x: leftWin.x
            y: fv.height - fv.footH - Theme.s2
            width: pageArea.totalW
            horizontalAlignment: Text.AlignHCenter
            color: fv.th.dim
            font.family: Theme.fUi; font.features: ({ "tnum": 1 })
            font.pixelSize: Math.max(11, Math.round(fv.fs * 0.6))
            textFormat: Text.PlainText
            text: {
                var left = fv.tops.length - fv.pageIdx - fv.step;
                var here = fv.layout === "spread" && fv.pageIdx + 1 < fv.tops.length
                         ? (fv.pageIdx + 1) + "–" + (fv.pageIdx + 2) : String(fv.pageIdx + 1);
                return qsTr("%1 of %2").arg(here).arg(fv.tops.length)
                     + (left > 0 ? "  ·  " + (left === 1 ? qsTr("1 page left in this chapter") : qsTr("%1 pages left in this chapter").arg(left)) : "");
            }
        }
        // click the margins to turn the page
        MouseArea {
            x: 0; y: 0
            width: Math.max(Theme.s8, leftWin.x - 2)
            height: parent.height
            cursorShape: Qt.PointingHandCursor
            onClicked: { fv.focusWanted(); fv.prev(); }
        }
        MouseArea {
            x: leftWin.x + pageArea.totalW + 2
            y: 0
            width: Math.max(Theme.s8, parent.width - x)
            height: parent.height
            cursorShape: Qt.PointingHandCursor
            onClicked: { fv.focusWanted(); fv.next(); }
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            z: -1
            property real acc: 0
            onWheel: function (e) {
                acc += e.angleDelta.y;
                if (Math.abs(acc) >= 120 && !turnGuard.running) {
                    var d = acc < 0 ? 1 : -1;
                    acc = 0;
                    turnGuard.restart();
                    if (d > 0) fv.next(); else fv.prev();
                }
            }
        }
    }

    // the text itself: `left` is the main column (scroll) or the left page; `right` the facing page
    Loader {
        id: left
        sourceComponent: FlowText { winTop: fv.paged ? (fv.tops[fv.pageIdx] || 0) : 0; winBottom: fv.paged ? fv.bottomOf(fv.pageIdx) : -1 }
        onLoaded: relayoutT.restart()
    }
    // the column moves between the Flickable (scroll) and the left page window (paged)
    property Item holderItem: null
    function placeText() {
        left.parent = fv.paged ? leftWin : fv.holderItem;
        relayoutT.restart();
    }
    onPagedChanged: Qt.callLater(fv.placeText)
    onHolderItemChanged: Qt.callLater(fv.placeText)
    Component.onCompleted: Qt.callLater(fv.placeText)
    Loader {
        id: right
        parent: rightWin
        active: fv.layout === "spread"
        sourceComponent: FlowText { winTop: fv.tops[fv.pageIdx + 1] !== undefined ? fv.tops[fv.pageIdx + 1] : 1e9; winBottom: fv.bottomOf(fv.pageIdx + 1) }
    }
    function bottomOf(k) {
        if (k + 1 < fv.tops.length) return fv.tops[k + 1];
        return (fv.tops[k] || 0) + fv.pageH;
    }

    // ── one column of text, shown from `top` to `bottom` ───────────────────────────────────────
    component FlowText: Item {
        id: ft
        property real winTop: 0
        property real winBottom: -1
        readonly property alias edit: te
        width: fv.colW
        height: ft.winBottom >= 0 ? Math.max(0, ft.winBottom - ft.winTop) : te.contentHeight
        clip: ft.winBottom >= 0
        Item {
            y: -ft.winTop
            width: fv.colW
            height: te.contentHeight
            // highlights sit UNDER the words
            Repeater {
                model: { fv.hlRev; fv.layoutRev; return fv.highlights.filter(function (h) { return h.ch === fv.ch && h.end > h.start; }); }
                delegate: Item {
                    id: hlItem
                    required property var modelData
                    Repeater {
                        model: { fv.layoutRev; return fv.rangeRects(te, hlItem.modelData.start, hlItem.modelData.end); }
                        delegate: Rectangle {
                            required property var modelData
                            x: modelData[0] - 1; y: modelData[1] - 1
                            width: modelData[2] + 2; height: modelData[3] + 2
                            radius: 2
                            color: (Pal.marks[hlItem.modelData.color] || Pal.marks.yellow).fill
                            opacity: Pal.markAlpha(fv.th.dark)
                        }
                    }
                    // a highlight with a note: a dot in the margin
                    Rectangle {
                        visible: !!(hlItem.modelData.note && hlItem.modelData.note.length)
                        readonly property var r0: { fv.layoutRev; return te.positionToRectangle(hlItem.modelData.start); }
                        x: -14; y: r0.y + r0.height / 2 - 4
                        width: 8; height: 8; radius: 4
                        color: (Pal.marks[hlItem.modelData.color] || Pal.marks.yellow).fill
                    }
                }
            }
            Repeater {
                model: fv.chMatches.length < 400 ? fv.chMatches : fv.chMatches.slice(0, 400)
                delegate: Item {
                    id: mItem
                    required property var modelData
                    required property int index
                    readonly property bool now: mItem.index === fv.nowMatch
                    Repeater {
                        model: { fv.layoutRev; return fv.rangeRects(te, mItem.modelData[0], mItem.modelData[1]); }
                        delegate: Rectangle {
                            required property var modelData
                            x: modelData[0] - 2; y: modelData[1] - 1
                            width: modelData[2] + 4; height: modelData[3] + 2
                            radius: 2
                            color: mItem.now ? Pal.findNow : Pal.findAll
                            opacity: mItem.now ? 0.42 : 0.22
                            border.width: mItem.now ? 1.5 : 0
                            border.color: Pal.findNow
                        }
                    }
                }
            }
            TextEdit {
                id: te
                width: fv.colW
                readOnly: true
                selectByMouse: true
                persistentSelection: true
                activeFocusOnPress: false
                textFormat: TextEdit.RichText
                wrapMode: TextEdit.Wrap
                color: fv.th.ink
                selectionColor: fv.th.sel
                selectedTextColor: fv.th.selInk
                font.family: fv.family
                font.pixelSize: fv.fs
                renderType: Text.QtRendering
                text: fv.shown   // plaintext-ok: the page of a book. reader-io.py writes this HTML itself: known tags only, every word escaped, pictures only from inside the book
                onSelectedTextChanged: if (te.selectedText.length) {
                    if (fv.selEdit && fv.selEdit !== te) fv.selEdit.deselect();
                    fv.selEdit = te;
                }
                onLinkActivated: function (link) { fv.follow(link); }
                HoverHandler {
                    cursorShape: te.hoveredLink.length ? Qt.PointingHandCursor : Qt.IBeamCursor
                }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: function (ep) {
                        fv.focusWanted();
                        if (te.selectedText.length) return;
                        var h = fv.highlightAtPos(te.positionAt(ep.position.x, ep.position.y));
                        if (h) {
                            var g = te.mapToItem(null, ep.position.x, ep.position.y);
                            fv.highlightTapped(h, g.x, g.y);
                        }
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: function (ep) {
                        var pos = te.positionAt(ep.position.x, ep.position.y);
                        var g = te.mapToItem(null, ep.position.x, ep.position.y);
                        var inSel = te.selectedText.length > 0 && pos >= te.selectionStart && pos <= te.selectionEnd;
                        fv.contextAt(g.x, g.y, { pos: pos, inSel: inSel, highlight: fv.highlightAtPos(pos), link: te.linkAt(ep.position.x, ep.position.y) });
                    }
                }
                onSelectionEndChanged: selDone.restart()
                Timer {
                    id: selDone
                    interval: 260
                    onTriggered: if (te.selectedText.length) {
                        var r = te.positionToRectangle(te.selectionStart);
                        var g = te.mapToItem(null, r.x, r.y);
                        fv.selectionDone(g.x, g.y);
                    }
                }
            }
        }
    }

    function follow(link) {
        var s = String(link);
        if (s.indexOf("nyx:") === 0) {
            var body = s.substring(4), hash = body.indexOf("#");
            var n = parseInt(hash >= 0 ? body.substring(0, hash) : body);
            var frag = hash >= 0 ? body.substring(hash + 1) : "";
            if (isNaN(n) || n < 0) n = fv.ch;
            fv.jumpedFrom(fv.ch, fv.off);
            fv.goAnchor(n, frag);
        } else {
            fv.externalLink(s);
        }
    }
    signal jumpedFrom(int ch, int off)
    // a link to an anchor: load the chapter, then find where the anchor's name sits
    function goAnchor(n, frag) {
        fv.go(n, 0);
        if (!frag.length) return;
        anchorFind.frag = frag;
        anchorFind.n = n;
        anchorFind.restart();
    }
    Timer {
        id: anchorFind
        property string frag: ""
        property int n: -1
        interval: 120
        repeat: true
        property int tries: 0
        onTriggered: {
            if (fv.ch !== n || fv.loading) { if (++tries > 40) { stop(); tries = 0; } return; }
            stop();
            tries = 0;
            // the raw chapter carries <a name="frag">: the characters before it, as text, give the offset
            var i = fv.raw.indexOf('<a name="' + frag + '"');
            if (i < 0) return;
            var before = fv.raw.substring(0, i).replace(/<img[^>]*>/g, "\ufffc").replace(/<br\/?>/g, "\n")
                .replace(/<\/(p|h\d|li|div|blockquote|pre|tr|center)>/g, "\n").replace(/<[^>]+>/g, "")
                .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&").replace(/&quot;/g, "\"").replace(/&#x27;/g, "'");
            fv.showOffset(Math.max(0, before.replace(/\n+/g, "\n").length - 1));
        }
    }
}
