pragma ComponentBehavior: Bound
// Nyxus Mail — the message being written (Q-039a2, 2026-12-04). Opened over the Mail window by Mail.qml.
//
//   FROM     every account and alias on this computer (the reply comes from the address it was sent to)
//   TO / CC / BCC   address completion learned from mail and from what was sent: arrows + Enter / Tab pick
//   BODY     rich text (bold, italic, underline, strike, bullets, numbers, quote, link, pictures inline, clear)
//            or plain text, switchable; spelling underlined as you type (hunspell) with suggestions on right-click
//   FILES    attach (Nyxus Open dialog), drop files on the window, drop pictures into the text; sizes shown and a
//            warning when they add up to more than the provider takes
//   SEND     Send (with Undo), Send later (presets or a date and time), "remind me if nobody answers",
//            templates, drafts saved every 2 s and never lost
import Quickshell
import QtQuick
import QtQuick.Layouts
import "MailLogic.js" as ML
import "./appkit"

Item {
    id: cmp
    required property var app
    anchors.fill: parent
    visible: cmp.app.composeOn

    property var draft: ({})
    property bool rich: true
    property bool showCc: false
    property string err: ""
    property var files: []              // [{path, size, image, ok}]
    property var spell: []              // [{word, start, len, sugg}]
    property int spellRev: 0
    property var ignored: ({})
    property string spellFor: ""
    property bool followUp: false
    property bool savedOnce: false
    property real savedAt: 0
    property int lastLen: 0
    property int loads: 0               // which letter this is: an answer for the one before does not land in it
    property string saveErr: ""         // the last save was refused: said until one works
    // completion
    property var hits: []
    property int hitIdx: 0
    property var hitField: null
    readonly property real totalBytes: { var t = 0; for (var i = 0; i < cmp.files.length; i++) t += cmp.files[i].size || 0; return t; }
    readonly property var ids: ML.identities(cmp.app.accounts)
    readonly property var ident: {
        for (var i = 0; i < cmp.ids.length; i++)
            if (cmp.ids[i].account === cmp.draft.account && cmp.ids[i].email === (cmp.draft.fromEmail || "")) return cmp.ids[i];
        for (var j = 0; j < cmp.ids.length; j++) if (cmp.ids[j].account === cmp.draft.account && cmp.ids[j].primary) return cmp.ids[j];
        return cmp.ids.length ? cmp.ids[0] : null;
    }
    readonly property int limitMB: cmp.app.maxMB(cmp.draft.account)
    readonly property bool tooBig: cmp.totalBytes > cmp.limitMB * 1048576

    // ── load / read ──────────────────────────────────────────────────────────────────────────────────────────
    function load(d) {
        cmp.draft = d;
        cmp.rich = d.rich !== undefined ? !!d.rich : cmp.app.prefs.compose !== "plain";
        cmp.showCc = !!(d.cc || d.bcc);
        cmp.err = ""; cmp.saveErr = "";
        cmp.loads++;
        cmp.followUp = !!d.followUp;
        cmp.spell = []; cmp.spellFor = ""; cmp.hits = [];
        cmp.savedOnce = !!d.id && !d.fresh;
        cTo.text = d.to || ""; cCc.text = d.cc || ""; cBcc.text = d.bcc || ""; cSubj.text = d.subject || "";
        body.textFormat = cmp.rich ? TextEdit.RichText : TextEdit.PlainText;
        body.text = cmp.rich ? (d.html && d.html.length ? d.html : ML.textToHtml(d.text || "")) : (d.text || "");
        cmp.lastLen = body.length;
        cmp.files = [];
        cmp.addFiles(d.attachments || [], true);
        Qt.callLater(function () {
            if (!String(d.to || "").length) cTo.focusField();
            else { body.forceActiveFocus(); body.cursorPosition = d.caretTop ? 0 : body.length; }
            spellT.restart();
        });
    }
    function plainText() { return body.getText(0, body.length).split("\u2029").join("\n").split("\u2028").join("\n"); }
    function read() {
        var d = Object.assign({}, cmp.draft);
        delete d.fresh;
        d.to = cTo.text; d.cc = cCc.text; d.bcc = cBcc.text; d.subject = cSubj.text;
        d.rich = cmp.rich;
        d.text = cmp.plainText();
        d.html = cmp.rich ? body.text : "";
        d.inline = cmp.rich ? ML.inlineImages(body.text) : [];
        d.attachments = cmp.files.map(function (f) { return f.path; });
        d.followUp = cmp.followUp ? (cmp.app.prefs.followDays || 3) : 0;
        var id = cmp.ident;
        d.from = id ? { name: id.name, email: id.email, replyTo: id.replyTo } : null;
        d.fromEmail = id ? id.email : "";
        return d;
    }
    function isEmpty() {
        var d = cmp.read();
        return !d.to.trim().length && !d.cc.trim().length && !d.subject.trim().length && !d.attachments.length
               && !ML.ownWords(d.text, cmp.ident ? cmp.ident.signature : "").length;
    }
    function edited() { draftT.restart(); }
    Timer { id: draftT; interval: 2000; onTriggered: cmp.saveNow() }
    function saveNow() {
        if (!cmp.app.composeOn || cmp.isEmpty()) return;
        var d = cmp.read();
        cmp.save(d, null);
    }
    function save(d, done) {
        var no = cmp.loads;
        cmp.app.write(cmp.app.local, ["savedraft"], d, function (r) {
            if (no === cmp.loads) {
                if (r.ok) {
                    var x = Object.assign({}, cmp.draft); x.id = r.id; cmp.draft = x;
                    cmp.savedOnce = true; cmp.savedAt = Date.now();
                    if (cmp.err === cmp.saveErr) cmp.err = "";
                    cmp.saveErr = "";
                } else { cmp.saveErr = qsTr("Not saved: %1").arg(r.error); cmp.err = cmp.saveErr; }
            }
            if (r.ok) cmp.app.loadDrafts();
            if (done) done(r);
        });
    }
    // done(answer) once everything that stands in the writer is on the disk, or could not be put there
    function keep(done) {
        draftT.stop();
        var d = cmp.read(), no = cmp.loads;
        cmp.save(d, function (r) {
            if (no !== cmp.loads) return;                              // another letter by now
            var x = cmp.read();
            if (r.ok && (x.text !== d.text || x.html !== d.html || x.to !== d.to || x.cc !== d.cc || x.bcc !== d.bcc || x.subject !== d.subject || x.attachments.length !== d.attachments.length)) { cmp.keep(done); return; }      // typed on meanwhile
            done(r);
        });
    }
    function stopTimers() { draftT.stop(); spellT.stop(); }

    // ── From ─────────────────────────────────────────────────────────────────────────────────────────────────
    function setIdentity(i) {
        var d = Object.assign({}, cmp.draft), old = cmp.ident;
        d.account = i.account; d.fromEmail = i.email;
        cmp.draft = d;
        // the signature follows the identity when it is still the one that was put in
        if (old && old.signature !== i.signature && old.signature.length && !cmp.rich) {
            var t = body.text, s = "\n-- \n" + old.signature;
            if (t.indexOf(s) >= 0) body.text = t.replace(s, i.signature.length ? "\n-- \n" + i.signature : "");
        }
        cmp.edited();
    }
    function fromMenu() {
        return cmp.ids.map(function (i) {
            var a = cmp.app.acctById(i.account);
            return { label: (i.name ? i.name + " <" + i.email + ">" : i.email) + (a && a.label ? "  ·  " + a.label : ""), icon: i.primary ? "mail" : "user",
                     check: cmp.ident && cmp.ident.email === i.email && cmp.ident.account === i.account, action: function () { cmp.setIdentity(i); } };
        });
    }

    // ── completion ───────────────────────────────────────────────────────────────────────────────────────────
    function complete(field, t) {
        cmp.hitField = field;
        cmp.hits = ML.suggest(cmp.app.contacts, ML.lastWord(t), ML.addresses(t).slice(0, -1), 6);
        cmp.hitIdx = 0;
    }
    function pick(c) {
        var f = cmp.hitField;
        if (!f || !c) return;
        f.text = ML.replaceLast(f.text, c.name ? c.name.replace(/[<>,;"]/g, "") + " <" + c.email + ">" : c.email);
        cmp.hits = [];
        f.focusField();
        f.inputItem.cursorPosition = f.text.length;
        cmp.edited();
    }
    function fieldKey(f, ev) {
        if (!cmp.hits.length || cmp.hitField !== f) return;
        if (ev.key === Qt.Key_Down) { cmp.hitIdx = (cmp.hitIdx + 1) % cmp.hits.length; ev.accepted = true; }
        else if (ev.key === Qt.Key_Up) { cmp.hitIdx = (cmp.hitIdx + cmp.hits.length - 1) % cmp.hits.length; ev.accepted = true; }
        else if (ev.key === Qt.Key_Tab) { cmp.pick(cmp.hits[cmp.hitIdx]); ev.accepted = true; }
        else if (ev.key === Qt.Key_Escape) { cmp.hits = []; ev.accepted = true; }
    }

    // ── rich text ────────────────────────────────────────────────────────────────────────────────────────────
    function ensureSel() { if (body.selectionStart === body.selectionEnd) body.selectWord(); }
    function fmt(k) {
        if (!cmp.rich) { cmp.app.say(qsTr("Formatting is for rich text. Switch with the Aa button.")); return; }
        cmp.ensureSel();
        var s = body.cursorSelection, f = s.font;
        if (k === "b") f.bold = !f.bold;
        else if (k === "i") f.italic = !f.italic;
        else if (k === "u") f.underline = !f.underline;
        else if (k === "s") f.strikeout = !f.strikeout;
        s.font = f;
        cmp.edited();
    }
    function selBlock() {
        if (body.selectionStart !== body.selectionEnd) return;
        var t = cmp.plainText(), p = body.cursorPosition;
        var a = t.lastIndexOf("\n", p - 1) + 1, b = t.indexOf("\n", p);
        body.select(a, b < 0 ? t.length : b);
    }
    function wrapLines(open, close, item) {
        if (!cmp.rich) {
            cmp.selBlock();
            var s0 = body.selectionStart, lines0 = body.getText(s0, body.selectionEnd).split("\n");
            body.remove(s0, body.selectionEnd);
            body.insert(s0, lines0.map(function (l, i) { return (item === "ol" ? (i + 1) + ". " : item === "q" ? "> " : "• ") + l; }).join("\n"));
            cmp.edited();
            return;
        }
        cmp.selBlock();
        var s = body.selectionStart, e = body.selectionEnd;
        var lines = body.getText(s, e).split("\u2029").join("\n").split("\n");
        body.remove(s, e);
        var inner = item === "q" ? lines.map(ML.esc).join("<br>") : lines.map(function (l) { return "<li>" + ML.esc(l) + "</li>"; }).join("");
        body.insert(s, open + inner + close);
        cmp.edited();
    }
    function clearFormat() {
        if (!cmp.rich) return;
        cmp.ensureSel();
        var s = body.selectionStart, t = body.getText(s, body.selectionEnd);
        body.remove(s, body.selectionEnd);
        body.insert(s, ML.textToHtml(t));
        cmp.edited();
    }
    function link() {
        var sel = body.selectedText;
        cmp.app.askText({ title: qsTr("Add a link"), label: qsTr("Web address"), text: /^https?:\/\//.test(sel) ? sel : "https://", accept: qsTr("Add link") }, function (u) {
            u = String(u || "").trim();
            if (!/^(https?:\/\/|mailto:)\S+$/i.test(u)) { if (u.length) cmp.app.say(qsTr("A link starts with https:// or mailto:")); return; }
            body.forceActiveFocus();
            if (cmp.rich) {
                if (body.selectionStart !== body.selectionEnd) body.cursorSelection.linkTo(u);
                else body.insert(body.cursorPosition, "<a href=\"" + ML.esc(u) + "\">" + ML.esc(u) + "</a>&nbsp;");
            } else body.insert(body.cursorPosition, u);
            cmp.edited();
        });
    }
    function insertPictures(paths) {
        if (!paths.length) return;
        if (!cmp.rich) { cmp.addFiles(paths); return; }
        cmp.app.local.run(["fileinfo", JSON.stringify(paths)], function (r) {
            if (!r.ok) return;
            r.files.forEach(function (f) {
                if (!f.ok || !f.image) { cmp.addFiles([f.path]); return; }
                var w = f.width ? Math.min(f.width, 520) : 480;
                body.insert(body.cursorPosition, "<img src=\"file://" + encodeURI(f.path) + "\" width=\"" + w + "\">");
            });
            cmp.edited();
        });
    }
    function setRich(on) {
        if (on === cmp.rich) return;
        if (!on) {
            var plain = cmp.plainText();
            var pics = ML.inlineImages(body.text);
            cmp.rich = false;
            body.textFormat = TextEdit.PlainText;
            body.text = plain.split("\ufffc").join("");
            if (pics.length) { cmp.addFiles(pics); cmp.app.say(qsTr("Plain text has no pictures in the text: they were attached instead.")); }
        } else {
            var t = body.text;
            cmp.rich = true;
            body.textFormat = TextEdit.RichText;
            body.text = ML.textToHtml(t);
        }
        cmp.spell = [];
        spellT.restart();
        cmp.edited();
    }

    // ── files ────────────────────────────────────────────────────────────────────────────────────────────────
    function addFiles(paths, quiet) {
        var have = {};
        cmp.files.forEach(function (f) { have[f.path] = true; });
        var add = paths.filter(function (p) { return p && !have[p]; });
        if (!add.length) return;
        cmp.files = cmp.files.concat(add.map(function (p) { return { path: p, size: 0, image: false, ok: true }; }));
        cmp.app.local.run(["fileinfo", JSON.stringify(add)], function (r) {
            if (!r.ok) return;
            var by = {};
            r.files.forEach(function (f) { by[f.path] = f; });
            var gone = r.files.filter(function (f) { return !f.ok; }), bad = {};
            gone.forEach(function (f) { bad[f.path] = true; });
            // a folder or an unreadable file never stays on the message as a 0 B chip
            cmp.files = cmp.files.filter(function (f) { return !bad[f.path]; }).map(function (f) { return by[f.path] ? by[f.path] : f; });
            if (gone.length && !quiet) {
                var nm = String(gone[0].path).split("/").pop();
                cmp.app.say(gone[0].dir ? qsTr("“%1” is a folder. Mail attaches files; make an archive of it first (right-click it in Files ▸ Create archive).").arg(nm)
                                        : qsTr("“%1” couldn't be read.").arg(nm));
            }
            if (cmp.tooBig && cmp.app.prefs.attachWarn) cmp.app.say(qsTr("These files add up to %1, more than %2 takes in one message (%3 MB).").arg(ML.size(cmp.totalBytes)).arg(cmp.app.providerName(cmp.draft.account)).arg(cmp.limitMB));
        });
        if (!quiet) cmp.edited();
    }
    function dropFile(p) { cmp.files = cmp.files.filter(function (f) { return f.path !== p; }); cmp.edited(); }
    function urlsToPaths(urls) {
        var ps = [];
        for (var i = 0; i < urls.length; i++) { var u = String(urls[i]); if (u.indexOf("file://") === 0) ps.push(decodeURIComponent(u.substring(7))); }
        return ps;
    }

    // ── templates ────────────────────────────────────────────────────────────────────────────────────────────
    function useTemplate(t) {
        if (!cSubj.text.length && t.subject) cSubj.text = t.subject;
        body.forceActiveFocus();
        if (cmp.rich) body.insert(body.cursorPosition, ML.textToHtml(t.text || ""));
        else body.insert(body.cursorPosition, t.text || "");
        cmp.edited();
    }
    function templateMenu() {
        var rows = cmp.app.templates.map(function (t) { return { label: t.name || t.subject || qsTr("Template"), icon: "note", action: function () { cmp.useTemplate(t); } }; });
        if (rows.length) rows.push({ separator: true });
        rows.push({ label: qsTr("Save this message as a template…"), icon: "plus", action: function () {
            cmp.app.askText({ title: qsTr("Save as a template"), label: qsTr("Name"), text: cSubj.text, accept: qsTr("Save") }, function (n) {
                if (!String(n || "").trim().length) return;
                var t = cmp.app.templates.concat([{ name: String(n).trim(), subject: cSubj.text, text: ML.ownWords(cmp.plainText(), "") }]);
                cmp.app.saveList("templates", t, null, function () { cmp.app.say(qsTr("Template “%1” saved").arg(String(n).trim())); });
            });
        } });
        rows.push({ label: qsTr("Manage templates…"), icon: "gear", action: function () { cmp.app.openSheet("templates"); } });
        return rows;
    }

    // ── spelling ─────────────────────────────────────────────────────────────────────────────────────────────
    Timer { id: spellT; interval: 900; onTriggered: cmp.checkSpelling() }
    function checkSpelling() {
        if (!cmp.app.prefs.spell || !cmp.app.hunspell || !cmp.app.composeOn) { cmp.spell = []; return; }
        var t = cmp.plainText();
        if (t === cmp.spellFor) return;
        var asked = t;
        cmp.app.local.run(["spell", cmp.app.prefs.spellLang || "en_US"], function (r) {
            if (!r.ok || cmp.plainText() !== asked) return;      // typed on meanwhile: the next round is coming
            cmp.spellFor = asked;
            cmp.spell = r.words.filter(function (w) { return !cmp.ignored[w.word]; });
            cmp.spellRev++;
        }, t);
    }
    function shiftSpelling() {
        // text changed: move the marks after the edit along, drop the ones it touched (until the next check)
        var d = body.length - cmp.lastLen, p = body.cursorPosition;
        cmp.lastLen = body.length;
        if (!cmp.spell.length || d === 0) { cmp.spellRev++; return; }
        var edit0 = d > 0 ? p - d : p;
        cmp.spell = cmp.spell.filter(function (w) { return w.start + w.len < edit0 || w.start > edit0 + Math.max(0, -d) - 1 + (d > 0 ? 0 : 0); })
                             .map(function (w) { return w.start >= edit0 ? Object.assign({}, w, { start: w.start + d }) : w; });
        cmp.spellRev++;
    }
    function wordAt(pos) {
        for (var i = 0; i < cmp.spell.length; i++) { var w = cmp.spell[i]; if (pos >= w.start && pos <= w.start + w.len) return w; }
        return null;
    }
    function replaceWord(w, s) {
        body.remove(w.start, w.start + w.len);
        body.insert(w.start, cmp.rich ? ML.esc(s) : s);
        cmp.spell = cmp.spell.filter(function (x) { return x !== w; });
        cmp.edited();
    }
    function bodyMenu(x, y) {
        var pos = body.positionAt(x, y), w = cmp.wordAt(pos), rows = [];
        if (w) {
            w.sugg.forEach(function (s) { rows.push({ label: s, icon: "check", action: function () { cmp.replaceWord(w, s); } }); });
            if (!w.sugg.length) rows.push({ label: qsTr("No suggestions"), icon: "info", action: function () { } });
            rows.push({ label: qsTr("Add “%1” to the dictionary").arg(w.word), icon: "plus", action: function () {
                cmp.app.local.run(["addword", w.word], function () { });
                cmp.spell = cmp.spell.filter(function (x) { return x.word !== w.word; });
            } });
            rows.push({ label: qsTr("Ignore “%1”").arg(w.word), icon: "eye", action: function () {
                var ig = Object.assign({}, cmp.ignored); ig[w.word] = true; cmp.ignored = ig;
                cmp.spell = cmp.spell.filter(function (x) { return x.word !== w.word; });
            } });
            rows.push({ separator: true });
        }
        var has = body.selectionStart !== body.selectionEnd;
        rows.push({ label: qsTr("Cut"), icon: "clip", hint: "Ctrl+X", enabled: has, action: function () { body.cut(); } });
        rows.push({ label: qsTr("Copy"), icon: "clip", hint: "Ctrl+C", enabled: has, action: function () { body.copy(); } });
        rows.push({ label: qsTr("Paste"), icon: "note", hint: "Ctrl+V", enabled: body.canPaste, action: function () { body.paste(); } });
        rows.push({ label: qsTr("Select all"), icon: "check", hint: "Ctrl+A", action: function () { body.selectAll(); } });
        if (cmp.rich) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Bold"), icon: "type", hint: "Ctrl+B", action: function () { cmp.fmt("b"); } });
            rows.push({ label: qsTr("Italic"), icon: "type", hint: "Ctrl+I", action: function () { cmp.fmt("i"); } });
            rows.push({ label: qsTr("Link…"), icon: "globe", hint: "Ctrl+K", action: function () { cmp.link(); } });
            rows.push({ label: qsTr("Clear formatting"), icon: "x", action: function () { cmp.clearFormat(); } });
        }
        var g = body.mapToItem(null, x, y);
        Menu.openAtPointer(rows, null, w ? w.word : qsTr("Text"), cmp.app.x + g.x, cmp.app.y + g.y);
    }

    // ── sending ──────────────────────────────────────────────────────────────────────────────────────────────
    function sendNow() { cmp.app.trySend(cmp.read(), 0); }
    function sendMenu() {
        var rows = ML.laterChoices(Date.now()).map(function (c) {
            return { label: cmp.app.laterLabel(c.id) + "  ·  " + cmp.app.whenWords(c.when), icon: "clock", action: function () { cmp.app.trySend(cmp.read(), c.when); } };
        });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Pick a date and time…"), icon: "cal", action: function () {
            cmp.app.pickWhen(qsTr("Send it on"), function (ms) { if (ms) cmp.app.trySend(cmp.read(), ms); });
        } });
        return rows;
    }
    function onKey(ev) {
        var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0, shift = (ev.modifiers & Qt.ShiftModifier) !== 0;
        if (ctrl && (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter)) { cmp.sendNow(); return true; }
        if (ev.key === Qt.Key_Escape) { if (cmp.hits.length) { cmp.hits = []; return true; } cmp.app.closeCompose(true); return true; }
        if (ctrl && ev.key === Qt.Key_S) { if (!cmp.isEmpty()) cmp.keep(function (r) { cmp.app.say(r.ok ? qsTr("Draft saved") : cmp.saveErr); }); return true; }
        if (ctrl && shift && ev.key === Qt.Key_A) { cmp.app.pickAttachments(); return true; }
        if (ctrl && ev.key === Qt.Key_B) { cmp.fmt("b"); return true; }
        if (ctrl && ev.key === Qt.Key_I) { cmp.fmt("i"); return true; }
        if (ctrl && ev.key === Qt.Key_U) { cmp.fmt("u"); return true; }
        if (ctrl && ev.key === Qt.Key_K) { cmp.link(); return true; }
        if (ctrl && shift && (ev.key === Qt.Key_8 || ev.key === Qt.Key_Asterisk)) { cmp.wrapLines("<ul>", "</ul>", "ul"); return true; }
        if (ctrl && shift && (ev.key === Qt.Key_7 || ev.key === Qt.Key_Ampersand)) { cmp.wrapLines("<ol>", "</ol>", "ol"); return true; }
        if (ctrl && shift && (ev.key === Qt.Key_9 || ev.key === Qt.Key_ParenLeft)) { cmp.wrapLines("<blockquote>", "</blockquote>", "q"); return true; }
        return false;
    }

    // ══ VIEW ═════════════════════════════════════════════════════════════════════════════════════════════════
    component Tool: AppGhost { compact: true }
    component Lbl: Text { textFormat: Text.PlainText;
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tLabel
        renderType: Theme.textCrisp
        elide: Text.ElideRight
    }

    Rectangle { anchors.fill: parent; color: Theme.swaVoid; opacity: 0.45 }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = true; } }
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: function (drop) { var ps = cmp.urlsToPaths(drop.urls); if (ps.length) { cmp.addFiles(ps); drop.accept(); } }
    }
    Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
        id: card
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.s8 * 2, 920)
        height: Math.min(parent.height - Theme.s6 * 2, 700)
        radius: Theme.r3
        color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.swaSeamInk
        Keys.onPressed: function (ev) { ev.accepted = cmp.onKey(ev); }
        BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Text { textFormat: Text.PlainText; Layout.fillWidth: true; text: cSubj.text.length ? cSubj.text : (cmp.draft.inReplyTo ? qsTr("Reply") : qsTr("New message")); elide: Text.ElideRight; color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; renderType: Theme.textCrisp }
                Lbl { text: cmp.savedOnce ? qsTr("Draft saved %1").arg(Qt.formatTime(new Date(cmp.savedAt || Date.now()), Prefs.timeFmt)) : "" }
                Tool { icon: "x"; tip: qsTr("Close (kept in Drafts)"); keys: "Esc"; onTapped: cmp.app.closeCompose(true) }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                columnSpacing: Theme.s3
                rowSpacing: Theme.s2
                Lbl { Layout.preferredWidth: 58; text: qsTr("From") }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    // the account colour, next to the address it sends from
                    Rectangle { Layout.preferredWidth: 10; Layout.preferredHeight: 10; radius: 5; color: cmp.app.acctTone(cmp.draft.account) }
                    Tool {
                        id: fromBtn
                        Layout.fillWidth: true
                        Layout.maximumWidth: 560
                        icon: "user"
                        mark: cmp.ident ? (cmp.ident.name ? cmp.ident.name + " <" + cmp.ident.email + ">" : cmp.ident.email) : ""
                        tip: qsTr("Send from another address")
                        onTapped: { var g = fromBtn.mapToItem(null, 0, fromBtn.height); Menu.openAtPointer(cmp.fromMenu(), null, qsTr("From"), cmp.app.x + g.x, cmp.app.y + g.y); }
                    }
                }
                Item { Layout.preferredWidth: 1 }
                Lbl { Layout.preferredWidth: 58; text: qsTr("To") }
                SetField {
                    id: cTo
                    Layout.fillWidth: true
                    invalid: cmp.err.length > 0 && cmp.err.indexOf("send it to") >= 0
                    placeholder: qsTr("Name or address — commas between people")
                    onEdited: function (t) { cmp.edited(); cmp.complete(cTo, t); }
                    onAccepted: if (cmp.hits.length && cmp.hitField === cTo) cmp.pick(cmp.hits[cmp.hitIdx])
                    Keys.onPressed: function (ev) { cmp.fieldKey(cTo, ev); }
                }
                Tool { mark: cmp.showCc ? qsTr("Hide Cc") : qsTr("Cc / Bcc"); onTapped: cmp.showCc = !cmp.showCc }
                Lbl { Layout.preferredWidth: 58; visible: cmp.showCc; text: qsTr("Cc") }
                SetField {
                    id: cCc
                    Layout.fillWidth: true
                    Layout.columnSpan: 2
                    visible: cmp.showCc
                    onEdited: function (t) { cmp.edited(); cmp.complete(cCc, t); }
                    onAccepted: if (cmp.hits.length && cmp.hitField === cCc) cmp.pick(cmp.hits[cmp.hitIdx])
                    Keys.onPressed: function (ev) { cmp.fieldKey(cCc, ev); }
                }
                Lbl { Layout.preferredWidth: 58; visible: cmp.showCc; text: qsTr("Bcc") }
                SetField {
                    id: cBcc
                    Layout.fillWidth: true
                    Layout.columnSpan: 2
                    visible: cmp.showCc
                    placeholder: qsTr("hidden from the other people")
                    onEdited: function (t) { cmp.edited(); cmp.complete(cBcc, t); }
                    onAccepted: if (cmp.hits.length && cmp.hitField === cBcc) cmp.pick(cmp.hits[cmp.hitIdx])
                    Keys.onPressed: function (ev) { cmp.fieldKey(cBcc, ev); }
                }
                Lbl { Layout.preferredWidth: 58; text: qsTr("Subject") }
                SetField {
                    id: cSubj
                    Layout.fillWidth: true
                    Layout.columnSpan: 2
                    onEdited: function (t) { cmp.edited(); if (cmp.err.length) cmp.err = ""; cmp.hits = []; }
                    onAccepted: body.forceActiveFocus()
                }
            }
            // ── format bar ──
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                Tool { icon: "type"; mark: cmp.rich ? qsTr("Rich") : qsTr("Plain"); on: cmp.rich; tip: cmp.rich ? qsTr("Rich text — click for plain text") : qsTr("Plain text — click for rich text"); onTapped: cmp.setRich(!cmp.rich) }
                AppDiv { }
                Tool { mark: "B"; visible: cmp.rich; tip: qsTr("Bold"); keys: "Ctrl+B"; onTapped: cmp.fmt("b") }
                Tool { mark: "I"; visible: cmp.rich; tip: qsTr("Italic"); keys: "Ctrl+I"; onTapped: cmp.fmt("i") }
                Tool { mark: "U"; visible: cmp.rich; tip: qsTr("Underline"); keys: "Ctrl+U"; onTapped: cmp.fmt("u") }
                Tool { mark: "S"; visible: cmp.rich; tip: qsTr("Strikethrough"); onTapped: cmp.fmt("s") }
                Tool { icon: "list"; tip: qsTr("Bulleted list"); keys: "Ctrl+Shift+8"; onTapped: cmp.wrapLines("<ul>", "</ul>", "ul") }
                Tool { mark: "1."; tip: qsTr("Numbered list"); keys: "Ctrl+Shift+7"; onTapped: cmp.wrapLines("<ol>", "</ol>", "ol") }
                Tool { mark: "❝"; tip: qsTr("Quote"); keys: "Ctrl+Shift+9"; onTapped: cmp.wrapLines("<blockquote>", "</blockquote>", "q") }
                Tool { icon: "globe"; tip: qsTr("Link"); keys: "Ctrl+K"; onTapped: cmp.link() }
                Tool { icon: "img"; visible: cmp.rich; tip: qsTr("Picture in the text"); onTapped: cmp.app.pickPictures() }
                Tool { icon: "x"; visible: cmp.rich; tip: qsTr("Clear formatting"); onTapped: cmp.clearFormat() }
                Item { Layout.fillWidth: true }
                Tool { id: tplBtn; icon: "note"; mark: qsTr("Templates"); onTapped: { var g = tplBtn.mapToItem(null, 0, tplBtn.height); Menu.openAtPointer(cmp.templateMenu(), null, qsTr("Templates"), cmp.app.x + g.x, cmp.app.y + g.y); } }
                Tool {
                    icon: "check"; on: cmp.app.prefs.spell; visible: cmp.app.hunspell
                    tip: cmp.app.prefs.spell ? qsTr("Spelling is checked (click to stop)") : qsTr("Check spelling")
                    onTapped: { cmp.app.setPref("spell", !cmp.app.prefs.spell); cmp.spellFor = ""; spellT.restart(); }
                }
            }
            // ── the text ──
            RoseFace {
                plain: true; asWell: true; roseRadius: Theme.rPlate; poolA: 0.22; edgeInk: body.activeFocus ? Theme.soften(Theme.swaRoseLavender, 0.45) : "transparent"
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.r2
                color: Theme.swaSurface
                border.width: Theme.hair
                border.color: body.activeFocus ? Theme.swaLitLook[4] : Theme.swaSeamInk
                DropArea {
                    anchors.fill: parent
                    keys: ["text/uri-list"]
                    onDropped: function (drop) {
                        var ps = cmp.urlsToPaths(drop.urls);
                        if (!ps.length) return;
                        var pics = ps.filter(function (p) { return /\.(png|jpe?g|gif|webp)$/i.test(p); });
                        if (cmp.rich && pics.length) cmp.insertPictures(pics);
                        cmp.addFiles(ps.filter(function (p) { return pics.indexOf(p) < 0 || !cmp.rich; }));
                        drop.accept();
                    }
                }
                Flickable {
                    id: flick
                    anchors.fill: parent
                    anchors.margins: Theme.s5
                    contentHeight: body.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    TextEdit {
                        id: body
                        renderType: Theme.textCrisp
                        width: flick.width
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.RichText
                        color: Theme.swaTextValue
                        selectionColor: Qt.rgba(Theme.swaAccInk.r, Theme.swaAccInk.g, Theme.swaAccInk.b, 0.35)
                        selectedTextColor: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody + 1
                        selectByMouse: true
                        persistentSelection: true
                        onTextChanged: { cmp.edited(); cmp.shiftSpelling(); spellT.restart(); }
                        onContentHeightChanged: cmp.spellRev++
                        onWidthChanged: cmp.spellRev++
                        onCursorRectangleChanged: {
                            var r = body.cursorRectangle;
                            if (r.y < flick.contentY) flick.contentY = r.y;
                            else if (r.y + r.height > flick.contentY + flick.height) flick.contentY = r.y + r.height - flick.height;
                        }
                        Keys.onPressed: function (ev) { ev.accepted = cmp.onKey(ev); }
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { cmp.bodyMenu(ep.position.x, ep.position.y); } }
                        // the spelling marks: a copper wave under each word hunspell doesn't know
                        Repeater {
                            model: cmp.spell
                            delegate: Canvas {
                                id: wave
                                required property var modelData
                                readonly property rect r1: { cmp.spellRev; return body.positionToRectangle(wave.modelData.start); }
                                readonly property rect r2: { cmp.spellRev; return body.positionToRectangle(wave.modelData.start + wave.modelData.len); }
                                visible: wave.modelData.start + wave.modelData.len <= body.length && Math.abs(wave.r1.y - wave.r2.y) < 2 && wave.r2.x > wave.r1.x
                                x: wave.r1.x; y: wave.r1.y + wave.r1.height - 3
                                width: Math.max(4, wave.r2.x - wave.r1.x); height: 4
                                onWidthChanged: requestPaint()
                                property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
                                onPaint: {
                                    var c = getContext("2d");
                                    c.reset();
                                    c.strokeStyle = Theme.swaWeave;
                                    c.lineWidth = 1.2;   // pixel-lint: vector — canvas curve stroke: the width is a weight, not geometry
                                    c.beginPath();
                                    for (var i = 0; i <= wave.width; i += 2) { if (i === 0) c.moveTo(i, 1); else c.lineTo(i, (i / 2) % 2 ? 3 : 1); }
                                    c.stroke();
                                }
                            }
                        }
                    }
                }
                ScrollRail { flick: flick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                // address suggestions float over the text, under the field being typed in
                Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
                    visible: cmp.hits.length > 0 && !!cmp.hitField && cmp.hitField.editing
                    x: Theme.s4; y: -Theme.s2
                    width: Math.min(parent.width - Theme.s8, 520)
                    height: hitCol.implicitHeight + Theme.s2 * 2
                    radius: Theme.r1
                    color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
                    border.width: Theme.hair
                    border.color: Theme.mxBleed ? "transparent" : Theme.swaLitLook[4]
                    z: 5
                    Column {
                        id: hitCol
                        anchors.fill: parent
                        anchors.margins: Theme.s2
                        Repeater {
                            model: cmp.hits
                            delegate: RoseFace {
                                plain: true; asRow: true; on: hr.index === cmp.hitIdx; pressed: rfTap1.pressed; hot: hrHov.hovered
                                id: hr
                                required property var modelData
                                required property int index
                                width: hitCol.width; height: 34; radius: Theme.r1
                                color: hr.index === cmp.hitIdx || hrHov.hovered ? Qt.rgba(Theme.swaAccInk.r, Theme.swaAccInk.g, Theme.swaAccInk.b, Theme.aWash) : "transparent"
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3
                                    spacing: Theme.s3
                                    Text { textFormat: Text.PlainText; text: hr.modelData.name || hr.modelData.email; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; elide: Text.ElideRight; Layout.maximumWidth: 220; renderType: Theme.textCrisp }
                                    Lbl { Layout.fillWidth: true; text: hr.modelData.name ? hr.modelData.email : "" }
                                    NyxIcon { visible: !!hr.modelData.sent; name: "next"; size: 12; color: Theme.swaTextLabel }
                                }
                                HoverHandler { id: hrHov }
                                TapHandler { id: rfTap1; onTapped: cmp.pick(hr.modelData) }
                            }
                        }
                    }
                }
            }
            // ── attachments ──
            Flow {
                Layout.fillWidth: true
                visible: cmp.files.length > 0
                spacing: Theme.s2
                Repeater {
                    model: cmp.files
                    delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                        plain: true; hot: acHov.hovered; edgeInk: ac.modelData.ok === false ? Theme.swaWarnMi : "transparent"
                        id: ac
                        required property var modelData
                        width: Math.min(300, acRow.implicitWidth + Theme.s4 * 2); height: 32; radius: Theme.r1
                        color: Theme.swaSurface; border.width: Theme.hair; border.color: ac.modelData.ok === false ? Theme.swaWarnMi : acHov.hovered ? Theme.swaLitLook[4] : Theme.swaSeamInk
                        RowLayout {
                            id: acRow
                            anchors.fill: parent; anchors.leftMargin: Theme.s4; anchors.rightMargin: Theme.s3
                            spacing: Theme.s2
                            Item {                                // T-0171: a file you attach wears the picture of its kind, as in Files
                                implicitWidth: 14; implicitHeight: 14
                                LookIcons.Art { id: acArt; visible: acArt.drawn; anchors.centerIn: parent; size: 16; source: LookIcons.fileArt(String(ac.modelData.path || ""), false) }
                                NyxIcon { visible: !acArt.drawn; name: ac.modelData.image ? "img" : "clip"; size: 14; color: Theme.swaAccInk }
                            }
                            Text { textFormat: Text.PlainText; Layout.fillWidth: true; Layout.maximumWidth: 180; text: String(ac.modelData.path).split("/").pop(); elide: Text.ElideMiddle; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                            Lbl { text: ac.modelData.size ? ML.size(ac.modelData.size) : "" }
                            NyxIcon { name: "x"; size: 12; color: xHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft; HoverHandler { id: xHov } TapHandler { onTapped: cmp.dropFile(ac.modelData.path) } }
                        }
                        HoverHandler { id: acHov }
                    }
                }
                Rectangle {
                    height: 32; width: totRow.implicitWidth + Theme.s4 * 2; radius: Theme.r1
                    color: "transparent"; border.width: cmp.tooBig ? Theme.hair : 0; border.color: Theme.swaWarnMi
                    RowLayout {
                        id: totRow
                        anchors.centerIn: parent
                        spacing: Theme.s2
                        NyxIcon { visible: cmp.tooBig; name: "warn"; size: 14; color: Theme.swaWarnMi }
                        Lbl { text: cmp.tooBig ? qsTr("%1 — more than the %2 MB %3 takes").arg(ML.size(cmp.totalBytes)).arg(cmp.limitMB).arg(cmp.app.providerName(cmp.draft.account)) : qsTr("%1 in all").arg(ML.size(cmp.totalBytes)); color: cmp.tooBig ? Theme.swaWarnMi : Theme.swaTextSoft }
                    }
                }
            }
            // ── send row ──
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                SetButton { text: qsTr("Send"); icon: "next"; primary: true; onClicked: cmp.sendNow() }
                Tool { id: laterBtn; icon: "clock"; tip: qsTr("Send later"); onTapped: { var g = laterBtn.mapToItem(null, 0, laterBtn.height); Menu.openAtPointer(cmp.sendMenu(), null, qsTr("Send later"), cmp.app.x + g.x, cmp.app.y + g.y); } }
                Tool { icon: "clip"; mark: qsTr("Attach"); tip: qsTr("Attach files (or drop them here)"); keys: "Ctrl+Shift+A"; onTapped: cmp.app.pickAttachments() }
                Tool { icon: "bell"; on: cmp.followUp; mark: qsTr("Follow up"); tip: qsTr("Remind me if nobody answers in %1 days").arg(cmp.app.prefs.followDays || 3); onTapped: { cmp.followUp = !cmp.followUp; cmp.edited(); } }
                Lbl {
                    Layout.fillWidth: true
                    text: cmp.err.length ? cmp.err : qsTr("Ctrl+Enter sends · Esc keeps it in Drafts")
                    color: cmp.err.length ? Theme.swaWarnMi : Theme.swaTextLabel
                }
                Tool { icon: "trash"; mark: qsTr("Discard"); onTapped: cmp.app.discardCompose() }
            }
        }
    }
    // for the fence: what the composer holds right now
    // fence: type into To the way a person does (completion runs), and take a suggestion
    function typeTo(t) { cTo.text = t; cmp.edited(); cmp.complete(cTo, t); }
    function pickHit(i) { if (cmp.hits[i]) cmp.pick(cmp.hits[i]); }
    function snapshot() {
        var d = cmp.read();
        return { to: d.to, cc: d.cc, subject: d.subject, rich: cmp.rich, html: d.html.length, text: d.text.substring(0, 200), files: cmp.files.length,
                 bytes: cmp.totalBytes, tooBig: cmp.tooBig, spell: cmp.spell.map(function (w) { return w.word; }), hits: cmp.hits.map(function (h) { return h.email; }),
                 from: d.fromEmail, followUp: cmp.followUp, err: cmp.err, inline: d.inline.length };
    }
    function setBody(t) { body.forceActiveFocus(); body.insert(body.cursorPosition, t); }
    function selectAllBody() { body.forceActiveFocus(); body.selectAll(); }
    function selectWordAt(i) { body.forceActiveFocus(); body.cursorPosition = i; body.selectWord(); }
    function setError(e) { cmp.err = e; }
    function focusTo() { cTo.focusField(); }
}
