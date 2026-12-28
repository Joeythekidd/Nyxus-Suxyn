pragma ComponentBehavior: Bound
// Nyxus Mail — the smaller sheets (Q-039a2, 2026-12-04): Preferences, Rules, Templates, VIP and blocked senders,
// keyboard shortcuts, the one-line question (rename, new folder, link …), the date-and-time picker (snooze, remind,
// send later) and the unsubscribe sheet. One sheet shows at a time: `kind`.
import Quickshell
import QtQuick
import QtQuick.Layouts
import "MailLogic.js" as ML
import "./appkit"

ColumnLayout {
    id: sh
    required property var app
    property string kind: ""                 // prefs | rules | templates | vip | blocked | keys | prompt | when | unsub
    spacing: Theme.s3

    component Lbl: Text { textFormat: Text.PlainText;
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tLabel
        renderType: Theme.textCrisp
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
    component Title: Text { textFormat: Text.PlainText;
        color: Theme.swaTextValue
        font.family: Theme.fUiTitle
        font.pixelSize: Theme.typePx(26)
        font.weight: Theme.swaHeroW(Font.Medium)
        renderType: Theme.textCrisp
        elide: Text.ElideRight
        Layout.fillWidth: true
    }
    component Row2: RowLayout {
        id: r2
        property string label: ""
        property string hint: ""
        default property alias slotItems: r2slot.data
        Layout.fillWidth: true
        spacing: Theme.s3
        ColumnLayout {
            Layout.preferredWidth: 200
            Layout.alignment: Qt.AlignTop
            spacing: 0
            Text { textFormat: Text.PlainText; Layout.fillWidth: true; text: r2.label; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; wrapMode: Text.WordWrap; renderType: Theme.textCrisp }
            Text { textFormat: Text.PlainText; Layout.fillWidth: true; visible: r2.hint.length > 0; text: r2.hint; color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap; renderType: Theme.textCrisp }
        }
        RowLayout { id: r2slot; Layout.fillWidth: true; spacing: Theme.s2 }
    }
    component Seg: AppSeg { small: true; tight: true }
    component Done: RowLayout {
        id: dn
        property string label: qsTr("Done")
        signal done()
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        SetButton { text: dn.label; primary: true; onClicked: dn.done() }
    }

    // ════ PREFERENCES ════
    ColumnLayout {
        visible: sh.kind === "prefs"
        Layout.fillWidth: true
        spacing: Theme.s3
        readonly property var p: sh.app.prefs
        Title { text: qsTr("Mail preferences") }
        AppCap { label: qsTr("Reading") }
        Row2 { label: qsTr("Reading pane"); Seg { options: [{ value: "right", label: qsTr("Right") }, { value: "bottom", label: qsTr("Below") }, { value: "off", label: qsTr("Off") }]; value: sh.app.prefs.pane; onSelected: function (v) { sh.app.setPref("pane", v); } } }
        Row2 { label: qsTr("List density"); Seg { options: [{ value: "compact", label: qsTr("Compact") }, { value: "comfortable", label: qsTr("Comfortable") }, { value: "roomy", label: qsTr("Roomy") }]; value: sh.app.prefs.density; onSelected: function (v) { sh.app.setPref("density", v); } } }
        Row2 { label: qsTr("Preview lines"); Seg { options: [{ value: 0, label: qsTr("None") }, { value: 1, label: "1" }, { value: 2, label: "2" }, { value: 3, label: "3" }]; value: sh.app.prefs.previewLines; onSelected: function (v) { sh.app.setPref("previewLines", v); } } }
        Row2 { label: qsTr("Conversations"); hint: qsTr("Replies grouped under one row"); Seg { options: [{ value: true, label: qsTr("Grouped") }, { value: false, label: qsTr("Every message") }]; value: sh.app.prefs.threads; onSelected: function (v) { sh.app.setPref("threads", v); } } }
        Row2 { label: qsTr("Conversation order"); Seg { options: [{ value: "newest", label: qsTr("Newest on top") }, { value: "oldest", label: qsTr("Oldest on top") }]; value: sh.app.prefs.threadOrder; onSelected: function (v) { sh.app.setPref("threadOrder", v); } } }
        Row2 { label: qsTr("Mark as read"); Seg { options: [{ value: 0, label: qsTr("At once") }, { value: 1, label: qsTr("After 1 s") }, { value: 3, label: qsTr("After 3 s") }, { value: -1, label: qsTr("Never") }]; value: sh.app.prefs.markRead; onSelected: function (v) { sh.app.setPref("markRead", v); } } }
        Row2 { label: qsTr("Pictures from the internet"); hint: qsTr("Blocked pictures can't tell the sender you opened the mail"); Seg { options: [{ value: "block", label: qsTr("Ask first") }, { value: "show", label: qsTr("Always show") }]; value: sh.app.prefs.remote; onSelected: function (v) { sh.app.setPref("remote", v); } } }
        AppCap { label: qsTr("New mail") }
        Row2 { label: qsTr("Instant (push)"); hint: qsTr("Stays connected to each Inbox (IMAP IDLE) so mail shows up in seconds"); Seg { options: [{ value: true, label: qsTr("On") }, { value: false, label: qsTr("Off") }]; value: sh.app.prefs.push; onSelected: function (v) { sh.app.setPref("push", v); } } }
        Row2 { label: qsTr("Also check every"); Seg { options: [{ value: 0, label: qsTr("Never") }, { value: 1, label: "1 min" }, { value: 5, label: "5 min" }, { value: 15, label: "15 min" }, { value: 30, label: "30 min" }]; value: sh.app.prefs.checkEvery; onSelected: function (v) { sh.app.setPref("checkEvery", v); } } }
        Row2 { label: qsTr("Notifications"); Seg { options: [{ value: "all", label: qsTr("Every new mail") }, { value: "vip", label: qsTr("Only VIPs") }, { value: "off", label: qsTr("None") }]; value: !sh.app.prefs.notify ? "off" : sh.app.prefs.notifyVip ? "vip" : "all"; onSelected: function (v) { sh.app.setPref("notify", v !== "off"); sh.app.setPref("notifyVip", v === "vip"); } } }
        Row2 { label: qsTr("Unread count on the taskbar"); Seg { options: [{ value: true, label: qsTr("Show") }, { value: false, label: qsTr("Hide") }]; value: sh.app.prefs.badge; onSelected: function (v) { sh.app.setPref("badge", v); } } }
        Row2 { label: qsTr("When Mail is closed"); hint: qsTr("Keep checking, notify, and send scheduled mail"); Seg { options: [{ value: true, label: qsTr("Keep working") }, { value: false, label: qsTr("Stop") }]; value: sh.app.prefs.background; onSelected: function (v) { sh.app.setPref("background", v); } } }
        AppCap { label: qsTr("Writing") }
        Row2 { label: qsTr("New messages are"); Seg { options: [{ value: "rich", label: qsTr("Rich text") }, { value: "plain", label: qsTr("Plain text") }]; value: sh.app.prefs.compose; onSelected: function (v) { sh.app.setPref("compose", v); } } }
        Row2 {
            label: qsTr("Spelling")
            hint: sh.app.hunspell ? qsTr("Underlined as you type; right-click a word for suggestions") : qsTr("Needs hunspell, which isn't installed")
            Seg { options: [{ value: true, label: qsTr("Check") }, { value: false, label: qsTr("Off") }]; value: sh.app.prefs.spell; onSelected: function (v) { sh.app.setPref("spell", v); } }
            Seg { visible: sh.app.dicts.length > 1; options: sh.app.dicts.map(function (d) { return { value: d, label: d }; }); value: sh.app.prefs.spellLang; onSelected: function (v) { sh.app.setPref("spellLang", v); } }
        }
        Row2 { label: qsTr("Undo send"); hint: qsTr("How long Undo stays after Send"); Seg { options: [{ value: 0, label: qsTr("Off") }, { value: 5, label: "5 s" }, { value: 10, label: "10 s" }, { value: 20, label: "20 s" }, { value: 30, label: "30 s" }]; value: sh.app.prefs.undoSeconds; onSelected: function (v) { sh.app.setPref("undoSeconds", v); } } }
        Row2 { label: qsTr("Follow-up reminder after"); Seg { options: [{ value: 1, label: qsTr("1 day") }, { value: 3, label: qsTr("3 days") }, { value: 7, label: qsTr("1 week") }]; value: sh.app.prefs.followDays; onSelected: function (v) { sh.app.setPref("followDays", v); } } }
        Row2 { label: qsTr("Attachment checks"); hint: qsTr("Warn about a file mentioned but not attached, or files too big for the provider"); Seg { options: [{ value: true, label: qsTr("Warn me") }, { value: false, label: qsTr("Off") }]; value: sh.app.prefs.attachWarn; onSelected: function (v) { sh.app.setPref("attachWarn", v); } } }
        Row2 {
            label: qsTr("Quick replies")
            hint: qsTr("One-tap answers under a message, one per line")
            RoseFace {
                plain: true; asField: true; roseRadius: Theme.rPlate; edgeInk: qr.activeFocus ? Theme.swaRingInk : "transparent"
                Layout.fillWidth: true
                Layout.preferredHeight: 84
                radius: Theme.r1
                color: Theme.swaSurface
                border.width: Theme.hair
                border.color: qr.activeFocus ? Theme.swaLitLook[4] : Theme.swaSeamInk
                TextEdit {
                    id: qr
                    renderType: Theme.textCrisp
                    anchors.fill: parent; anchors.margins: Theme.s3
                    text: (sh.app.prefs.quickReplies || []).join("\n")
                    color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; selectByMouse: true; wrapMode: TextEdit.Wrap
                    selectionColor: Theme.soften(Theme.swaAccFill, 0.35)
                    onActiveFocusChanged: if (!activeFocus) sh.app.setPref("quickReplies", qr.text.split("\n").map(function (x) { return x.trim(); }).filter(function (x) { return x.length; }).slice(0, 8))
                }
            }
        }
        AppCap { label: qsTr("Junk and privacy") }
        Row2 { label: qsTr("Mail from blocked senders"); Seg { options: [{ value: "junk", label: qsTr("Goes to Junk") }, { value: "trash", label: qsTr("Goes to Trash") }]; value: sh.app.prefs.blockAction; onSelected: function (v) { sh.app.setPref("blockAction", v); } } }
        Row2 { label: qsTr("Muted conversations"); hint: qsTr("New replies are marked read, never notify"); Seg { options: [{ value: false, label: qsTr("Stay in the Inbox") }, { value: true, label: qsTr("Go to Archive") }]; value: sh.app.prefs.muteArchive; onSelected: function (v) { sh.app.setPref("muteArchive", v); } } }
        AppCap { label: qsTr("On this computer") }
        Row2 { label: qsTr("Messages kept per folder"); hint: qsTr("Older ones stay on the server and turn up in a search"); Seg { options: [{ value: 500, label: "500" }, { value: 2000, label: "2,000" }, { value: 10000, label: "10,000" }, { value: 0, label: qsTr("All") }]; value: sh.app.prefs.keep; onSelected: function (v) { sh.app.setPref("keep", v); } } }
        Row2 { label: qsTr("Read without internet"); hint: qsTr("The newest messages are saved whole, so they open offline"); Seg { options: [{ value: 0, label: qsTr("Only opened ones") }, { value: 50, label: qsTr("Newest 50") }, { value: 200, label: qsTr("Newest 200") }]; value: sh.app.prefs.offline; onSelected: function (v) { sh.app.setPref("offline", v); } } }
        Row2 {
            label: qsTr("Default mail app")
            hint: qsTr("Which app opens email links and .eml files")
            Text { textFormat: Text.PlainText; Layout.fillWidth: true; text: sh.app.defaultMailer; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; elide: Text.ElideRight; renderType: Theme.textCrisp }
            AppGhost { mark: qsTr("Change in Settings…"); onTapped: Bus.openSettings("apps") }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            AppGhost { icon: "filter"; mark: qsTr("Rules…"); onTapped: sh.app.openSheet("rules") }
            AppGhost { icon: "note"; mark: qsTr("Templates…"); onTapped: sh.app.openSheet("templates") }
            AppGhost { icon: "user"; mark: qsTr("VIPs…"); onTapped: sh.app.openSheet("vip") }
            AppGhost { icon: "shield"; mark: qsTr("Blocked…"); onTapped: sh.app.openSheet("blocked") }
            AppGhost { icon: "kb"; mark: qsTr("Shortcuts"); onTapped: sh.app.openSheet("keys") }
            Item { Layout.fillWidth: true }
            SetButton { text: qsTr("Done"); primary: true; onClicked: sh.app.closeSheet() }
        }
    }

    // ════ RULES ════
    property var rules: []
    property int ruleIdx: -1
    readonly property var rule: sh.ruleIdx >= 0 && sh.ruleIdx < sh.rules.length ? sh.rules[sh.ruleIdx] : null
    readonly property var fieldOpts: [{ value: "from", label: qsTr("From") }, { value: "to", label: qsTr("To / Cc") }, { value: "subject", label: qsTr("Subject") }, { value: "any", label: qsTr("Anywhere") }]
    readonly property var opOpts: [{ value: "contains", label: qsTr("has") }, { value: "is", label: qsTr("is") }, { value: "starts", label: qsTr("starts") }, { value: "ends", label: qsTr("ends") }, { value: "not", label: qsTr("hasn't") }]
    function doWords(a) {
        return ({ read: qsTr("Mark as read"), unread: qsTr("Mark as unread"), star: qsTr("Star"), unstar: qsTr("Remove star"), archive: qsTr("Archive"),
                  junk: qsTr("Move to Junk"), trash: qsTr("Move to Trash"), move: qsTr("Move to “%1”").arg(a.folder || "…"), flag: qsTr("Flag %1").arg(sh.app.flagName(a.colour || 0)) })[a.do] || a.do;
    }
    function ruleSummary(r) {
        var c = (r.conds || []).map(function (x) { return (sh.fieldOpts.filter(function (o) { return o.value === x.field; })[0] || {}).label + " " + (sh.opOpts.filter(function (o) { return o.value === x.op; })[0] || {}).label + " “" + x.value + "”"; });
        return c.join(r.match === "any" ? qsTr(" or ") : qsTr(" and ")) + "  →  " + (r.actions || []).map(sh.doWords).join(", ");
    }
    property var rulesWere: []               // the list the open sheet was made from
    function putRules(done) { var v = sh.rules; sh.app.saveList("rules", v, sh.rulesWere, function () { sh.rulesWere = v; if (done) done(); }); }
    function loadRules() { sh.rulesWere = sh.app.rules; sh.rules = JSON.parse(JSON.stringify(sh.app.rules)); sh.ruleIdx = -1; }
    function newRule(seed) {
        var r = Object.assign({ name: qsTr("New rule"), enabled: true, match: "all", conds: [{ field: "from", op: "contains", value: "" }], actions: [{ do: "read" }], stop: false }, seed || {});
        sh.rules = sh.rules.concat([r]);
        sh.ruleIdx = sh.rules.length - 1;
    }
    function setRule(k, v) { var c = sh.rules.slice(); c[sh.ruleIdx] = Object.assign({}, c[sh.ruleIdx]); c[sh.ruleIdx][k] = v; sh.rules = c; }
    function setCond(i, k, v) { var cs = sh.rule.conds.slice(); cs[i] = Object.assign({}, cs[i]); cs[i][k] = v; sh.setRule("conds", cs); }
    function setAct(i, v) { var as = sh.rule.actions.slice(); as[i] = v; sh.setRule("actions", as); }
    function actMenu(i) {
        var rows = ["read", "unread", "star", "unstar", "archive", "junk", "trash"].map(function (d) { return { label: sh.doWords({ do: d }), action: function () { sh.setAct(i, { do: d }); } }; });
        rows.push({ label: qsTr("Flag"), icon: "star", items: [0, 1, 2, 3, 4, 5, 6].map(function (c) { return { label: sh.app.flagName(c), action: function () { sh.setAct(i, { do: "flag", colour: c }); } }; }) });
        var fl = sh.app.allFolderNames();
        rows.push({ label: qsTr("Move to a folder"), icon: "folder", items: fl.map(function (f) { return { label: f, action: function () { sh.setAct(i, { do: "move", folder: f }); } }; }) });
        return rows;
    }
    function saveRules() {
        var bad = sh.rules.filter(function (r) { return !(r.conds || []).some(function (c) { return String(c.value).trim().length; }); });
        if (bad.length) { sh.app.say(qsTr("“%1” needs something to look for.").arg(bad[0].name)); return; }
        sh.putRules(function () { sh.app.say(qsTr("Rules saved. They run on new mail in every Inbox.")); });
        sh.ruleIdx = -1;
    }
    ColumnLayout {
        visible: sh.kind === "rules"
        Layout.fillWidth: true
        spacing: Theme.s3
        Title { text: sh.rule ? sh.rule.name : qsTr("Rules") }
        Lbl { visible: !sh.rule; text: qsTr("Rules sort new mail as it arrives in an Inbox — from top to bottom. Right-click a message for “Make a rule from this…”.") }
        Repeater {
            model: sh.rule ? [] : sh.rules
            delegate: RowLayout {
                id: rr
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: Theme.s2
                SetSwitch { checked: rr.modelData.enabled !== false; onToggled: function (v) { sh.ruleIdx = rr.index; sh.setRule("enabled", v); sh.ruleIdx = -1; } }
                AppRow { Layout.fillWidth: true; icon: "filter"; title: rr.modelData.name; sub: sh.ruleSummary(rr.modelData); onTapped: sh.ruleIdx = rr.index }
                AppGhost { icon: "up"; tip: qsTr("Run earlier"); visible: rr.index > 0; onTapped: { var c = sh.rules.slice(); var t = c[rr.index - 1]; c[rr.index - 1] = c[rr.index]; c[rr.index] = t; sh.rules = c; } }
                AppGhost { icon: "trash"; tip: qsTr("Delete this rule"); onTapped: { var c = sh.rules.slice(); c.splice(rr.index, 1); sh.rules = c; } }
            }
        }
        Lbl { visible: !sh.rule && !sh.rules.length; color: Theme.swaTextLabel; text: sh.app.listBad("rules") || qsTr("No rules yet.") }
        // one rule
        ColumnLayout {
            visible: !!sh.rule
            Layout.fillWidth: true
            spacing: Theme.s2
            Row2 { label: qsTr("Name"); SetField { Layout.fillWidth: true; text: sh.rule ? sh.rule.name : ""; onEdited: function (t) { sh.setRule("name", t); } } }
            Row2 { label: qsTr("When a new message matches"); Seg { options: [{ value: "all", label: qsTr("all of these") }, { value: "any", label: qsTr("any of these") }]; value: sh.rule ? sh.rule.match : "all"; onSelected: function (v) { sh.setRule("match", v); } } }
            Repeater {
                model: sh.rule ? sh.rule.conds : []
                delegate: RowLayout {
                    id: cr
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    Seg { options: sh.fieldOpts; value: cr.modelData.field; onSelected: function (v) { sh.setCond(cr.index, "field", v); } }
                    Seg { options: sh.opOpts; value: cr.modelData.op; onSelected: function (v) { sh.setCond(cr.index, "op", v); } }
                    SetField { Layout.fillWidth: true; text: cr.modelData.value; placeholder: qsTr("words or an address"); onEdited: function (t) { sh.setCond(cr.index, "value", t); } }
                    AppGhost { icon: "minus"; tip: qsTr("Remove"); visible: sh.rule.conds.length > 1; onTapped: { var cs = sh.rule.conds.slice(); cs.splice(cr.index, 1); sh.setRule("conds", cs); } }
                }
            }
            AppGhost { icon: "plus"; mark: qsTr("Another condition"); onTapped: sh.setRule("conds", sh.rule.conds.concat([{ field: "subject", op: "contains", value: "" }])) }
            Lbl { text: qsTr("Then") }
            Repeater {
                model: sh.rule ? sh.rule.actions : []
                delegate: RowLayout {
                    id: ar
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    AppGhost { id: actBtn; Layout.fillWidth: true; icon: "chevd"; mark: sh.doWords(ar.modelData); onTapped: sh.app.menuAt(actBtn, qsTr("Then"), sh.actMenu(ar.index)) }
                    AppGhost { icon: "minus"; tip: qsTr("Remove"); visible: sh.rule.actions.length > 1; onTapped: { var as = sh.rule.actions.slice(); as.splice(ar.index, 1); sh.setRule("actions", as); } }
                }
            }
            AppGhost { icon: "plus"; mark: qsTr("Another action"); onTapped: sh.setRule("actions", sh.rule.actions.concat([{ do: "star" }])) }
            Row2 { label: qsTr("Afterwards"); Seg { options: [{ value: false, label: qsTr("Keep checking rules") }, { value: true, label: qsTr("Stop here") }]; value: sh.rule ? !!sh.rule.stop : false; onSelected: function (v) { sh.setRule("stop", v); } } }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            AppGhost { visible: !sh.rule; icon: "plus"; mark: qsTr("New rule"); onTapped: sh.newRule(null) }
            AppGhost { visible: !sh.rule && sh.rules.length > 0; icon: "play"; mark: qsTr("Run on the Inbox now"); onTapped: { sh.putRules(); sh.app.runRulesNow(); } }
            AppGhost { visible: !!sh.rule; icon: "prev"; mark: qsTr("All rules"); onTapped: sh.ruleIdx = -1 }
            Item { Layout.fillWidth: true }
            AppGhost { mark: qsTr("Cancel"); onTapped: sh.app.closeSheet() }
            SetButton { text: qsTr("Save rules"); primary: true; onClicked: { sh.saveRules(); } }
        }
    }

    // ════ TEMPLATES ════
    property var tpls: []
    property int tplIdx: -1
    property var tplsWere: []
    function loadTemplates() { sh.tplsWere = sh.app.templates; sh.tpls = JSON.parse(JSON.stringify(sh.app.templates)); sh.tplIdx = sh.tpls.length ? 0 : -1; }
    // refused: the sheet stays, with what was typed. Typed on meanwhile: it stays too.
    function putTemplates() {
        var v = sh.tpls;
        sh.app.saveList("templates", v, sh.tplsWere, function () {
            sh.tplsWere = v;
            if (sh.kind === "templates" && sh.tpls === v) sh.app.closeSheet();
            sh.app.say(qsTr("Templates saved"));
        });
    }
    function setTpl(k, v) { var c = sh.tpls.slice(); c[sh.tplIdx] = Object.assign({}, c[sh.tplIdx]); c[sh.tplIdx][k] = v; sh.tpls = c; }
    ColumnLayout {
        visible: sh.kind === "templates"
        Layout.fillWidth: true
        spacing: Theme.s3
        Title { text: qsTr("Templates") }
        Lbl { text: qsTr("Text you send often. In a message: Templates ▾, or save the one you are writing.") }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            ColumnLayout {
                Layout.preferredWidth: 200
                Layout.alignment: Qt.AlignTop
                spacing: 0
                Repeater {
                    model: sh.tpls
                    delegate: AppRow { id: tr; required property var modelData; required property int index; Layout.fillWidth: true; icon: "note"; title: tr.modelData.name || qsTr("Template"); selected: tr.index === sh.tplIdx; onTapped: sh.tplIdx = tr.index }
                }
                AppGhost { icon: "plus"; mark: qsTr("New template"); onTapped: { sh.tpls = sh.tpls.concat([{ name: qsTr("New template"), subject: "", text: "" }]); sh.tplIdx = sh.tpls.length - 1; } }
            }
            ColumnLayout {
                Layout.fillWidth: true
                visible: sh.tplIdx >= 0
                spacing: Theme.s2
                Lbl { text: qsTr("Name") }
                SetField { Layout.fillWidth: true; text: sh.tplIdx >= 0 ? sh.tpls[sh.tplIdx].name : ""; onEdited: function (t) { sh.setTpl("name", t); } }
                Lbl { text: qsTr("Subject (used when the message has none)") }
                SetField { Layout.fillWidth: true; text: sh.tplIdx >= 0 ? (sh.tpls[sh.tplIdx].subject || "") : ""; onEdited: function (t) { sh.setTpl("subject", t); } }
                Lbl { text: qsTr("Text") }
                RoseFace {
                    plain: true; asField: true; roseRadius: Theme.rPlate; edgeInk: tplText.activeFocus ? Theme.swaRingInk : "transparent"
                    Layout.fillWidth: true; Layout.preferredHeight: 140; radius: Theme.r1; color: Theme.swaSurface; border.width: Theme.hair
                    border.color: tplText.activeFocus ? Theme.swaLitLook[4] : Theme.swaSeamInk
                    TextEdit {
                        id: tplText
                        renderType: Theme.textCrisp
                        anchors.fill: parent; anchors.margins: Theme.s3; wrapMode: TextEdit.Wrap; selectByMouse: true
                        color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; selectionColor: Theme.soften(Theme.swaAccFill, 0.35)
                        text: sh.tplIdx >= 0 ? (sh.tpls[sh.tplIdx].text || "") : ""
                        onTextChanged: if (activeFocus) sh.setTpl("text", tplText.text)
                    }
                }
                AppGhost { icon: "trash"; mark: qsTr("Delete this template"); onTapped: { var c = sh.tpls.slice(); c.splice(sh.tplIdx, 1); sh.tpls = c; sh.tplIdx = c.length ? 0 : -1; } }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            AppGhost { mark: qsTr("Cancel"); onTapped: sh.app.closeSheet() }
            SetButton { text: qsTr("Save"); primary: true; onClicked: sh.putTemplates() }
        }
    }

    // ════ VIP / BLOCKED ════
    readonly property var people: sh.kind === "vip" ? sh.app.vip : sh.kind === "blocked" ? sh.app.blocked : []
    ColumnLayout {
        visible: sh.kind === "vip" || sh.kind === "blocked"
        Layout.fillWidth: true
        spacing: Theme.s3
        Title { text: sh.kind === "vip" ? qsTr("VIPs") : qsTr("Blocked senders") }
        Lbl { text: sh.kind === "vip" ? qsTr("Mail from these people is marked, collected under VIP, and can be the only mail that notifies you.") : qsTr("New mail from these addresses goes straight to %1 without a notification.").arg(sh.app.prefs.blockAction === "trash" ? qsTr("Trash") : qsTr("Junk")) }
        RowLayout {
            Layout.fillWidth: true
            SetField { id: pAdd; Layout.fillWidth: true; placeholder: sh.kind === "vip" ? "name@example.com" : qsTr("an address, or @domain.com for all of it"); onAccepted: addBtn.clicked() }
            SetButton { id: addBtn; text: qsTr("Add"); onClicked: { var v = pAdd.text.trim().toLowerCase(); if (!v.length) return; sh.app.addPerson(sh.kind, v); pAdd.text = ""; } }
        }
        Repeater {
            model: sh.people
            delegate: RowLayout {
                id: pr
                required property var modelData
                Layout.fillWidth: true
                AppRow { Layout.fillWidth: true; icon: sh.kind === "vip" ? "heart" : "shield"; title: sh.app.nameFor(pr.modelData) || pr.modelData; sub: sh.app.nameFor(pr.modelData) ? pr.modelData : ""; tappable: false }
                AppGhost { icon: "x"; tip: qsTr("Remove"); onTapped: sh.app.dropPerson(sh.kind, pr.modelData) }
            }
        }
        Lbl { visible: !sh.people.length; color: Theme.swaTextLabel; text: sh.app.listBad(sh.kind) || (sh.kind === "vip" ? qsTr("No VIPs yet. Right-click a message ▸ Add sender to VIPs.") : qsTr("Nobody is blocked.")) }
        Done { onDone: sh.app.closeSheet() }
    }

    // ════ SHORTCUTS ════
    readonly property var keyRows: [
        ["Ctrl+N", qsTr("New message")], ["R / Ctrl+R", qsTr("Reply")], ["Shift+R / Ctrl+Shift+R", qsTr("Reply all")], ["F / Ctrl+Shift+F", qsTr("Forward")],
        ["E", qsTr("Archive")], ["Del / #", qsTr("Delete")], ["Ctrl+Z", qsTr("Undo delete, archive or move")], ["!", qsTr("Junk")], ["V", qsTr("Move to…")], ["S", qsTr("Star")], ["U / Ctrl+U", qsTr("Read / unread")],
        ["L", qsTr("Flag with a colour")], ["B", qsTr("Snooze")], ["H", qsTr("Remind me")], ["M", qsTr("Mute the conversation")],
        ["↑ ↓ / J K", qsTr("Previous / next message")], ["Shift+↑ ↓", qsTr("Select several")], ["Ctrl+A", qsTr("Select all")], ["Enter", qsTr("Open (reading pane off)")], ["Esc", qsTr("Back / clear")],
        ["/ / Ctrl+F", qsTr("Search")], ["Ctrl+1 … 9", qsTr("Inbox of account 1 … 9")], ["Ctrl+0", qsTr("All inboxes")], ["F5", qsTr("Check for new mail")],
        ["Ctrl+P", qsTr("Print")], ["Ctrl+S", qsTr("Save the message as .eml")], ["Ctrl+O", qsTr("Open an .eml file")], ["?", qsTr("This list")],
        ["Ctrl+Enter", qsTr("Send (writing)")], ["Ctrl+B / I / U / K", qsTr("Bold, italic, underline, link (writing)")], ["Ctrl+Shift+8 / 7 / 9", qsTr("Bullets, numbers, quote (writing)")], ["Ctrl+Shift+A", qsTr("Attach files (writing)")]
    ]
    ColumnLayout {
        visible: sh.kind === "keys"
        Layout.fillWidth: true
        spacing: Theme.s3
        Title { text: qsTr("Keyboard shortcuts") }
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: Theme.s4
            rowSpacing: Theme.s2
            Repeater {
                model: sh.keyRows.length * 2
                delegate: Text { textFormat: Text.PlainText;
                    id: kc
                    required property int index
                    readonly property var row: sh.keyRows[Math.floor(kc.index / 2)]
                    Layout.fillWidth: kc.index % 2 === 1
                    Layout.preferredWidth: kc.index % 2 === 0 ? 150 : -1
                    text: kc.row[kc.index % 2]
                    color: kc.index % 2 === 0 ? Theme.swaAccInk : Theme.swaTextValue
                    font.family: kc.index % 2 === 0 ? Theme.swaNum : Theme.fUi; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tLabel
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
            }
        }
        Done { onDone: sh.app.closeSheet() }
    }

    // ════ ONE-LINE QUESTION ════
    property var promptSpec: ({})
    property var promptCb: null
    function prompt(spec, cb) { sh.promptSpec = spec; sh.promptCb = cb; pField.text = spec.text || ""; Qt.callLater(function () { pField.focusField(); pField.inputItem.selectAll(); }); }
    function setPromptText(t) { pField.text = t; }
    function promptDone(ok) { var cb = sh.promptCb, t = pField.text; sh.promptCb = null; sh.app.closeSheet(); if (ok && cb) cb(t); }
    ColumnLayout {
        visible: sh.kind === "prompt"
        Layout.fillWidth: true
        spacing: Theme.s3
        Title { text: sh.promptSpec.title || "" }
        Lbl { text: sh.promptSpec.label || "" }
        SetField { id: pField; Layout.fillWidth: true; onAccepted: sh.promptDone(true); Keys.onEscapePressed: sh.promptDone(false) }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            AppGhost { mark: qsTr("Cancel"); onTapped: sh.promptDone(false) }
            SetButton { text: sh.promptSpec.accept || qsTr("OK"); primary: true; onClicked: sh.promptDone(true) }
        }
    }

    // ════ DATE AND TIME ════
    property var whenCb: null
    property string whenTitle: ""
    property real whenDay: 0
    property string whenTime: "08:00"
    readonly property real whenMs: { var t = ML.parseTime(sh.whenTime); if (!t || !sh.whenDay) return 0; var d = new Date(sh.whenDay); d.setHours(t[0], t[1], 0, 0); return d.getTime(); }
    function pickWhen(title, cb) {
        sh.whenTitle = title; sh.whenCb = cb;
        var d = new Date(); sh.whenDay = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1).getTime(); sh.whenTime = "08:00"; wTime.text = "08:00";
    }
    function whenDone(ok) { var cb = sh.whenCb, ms = sh.whenMs; sh.whenCb = null; sh.app.closeSheet(); if (ok && cb && ms > Date.now()) cb(ms); else if (ok && ms <= Date.now()) sh.app.say(qsTr("That time has passed.")); }
    ColumnLayout {
        visible: sh.kind === "when"
        Layout.fillWidth: true
        spacing: Theme.s3
        Title { text: sh.whenTitle }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.s2
            Repeater {
                model: sh.kind === "when" ? ML.nextDays(Date.now(), 14) : []
                delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    plain: true; pressed: rfTap1.pressed; hot: dcHov.hovered
                    id: dc
                    required property var modelData
                    on: dc.modelData.ms === sh.whenDay
                    width: 74; height: 58; radius: Theme.r1
                    color: dc.on ? Theme.soften(Theme.swaAccFill, Theme.aRim) : dcHov.hovered ? Theme.soften(Theme.swaAccFill, Theme.aWash) : Theme.swaSurface
                    border.width: Theme.hair
                    border.color: dc.on ? Theme.soften(Theme.swaAccFill, Theme.aFocus) : Theme.swaSeamInk
                    Column {
                        anchors.centerIn: parent
                        Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; text: dc.modelData.rel === 0 ? qsTr("Today") : dc.modelData.rel === 1 ? qsTr("Tomorrow") : Qt.locale().dayName(dc.modelData.dow, Locale.ShortFormat); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                        Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; text: String(dc.modelData.day); color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tTitle; renderType: Theme.textCrisp }
                        Text { textFormat: Text.PlainText; anchors.horizontalCenter: parent.horizontalCenter; text: Qt.locale().monthName(dc.modelData.month, Locale.ShortFormat); color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                    }
                    HoverHandler { id: dcHov }
                    TapHandler { id: rfTap1; onTapped: sh.whenDay = dc.modelData.ms }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            Lbl { Layout.fillWidth: false; text: qsTr("Time") }
            SetField { id: wTime; Layout.preferredWidth: 100; numeric: true; invalid: !ML.parseTime(wTime.text); onEdited: function (t) { sh.whenTime = t; } onAccepted: sh.whenDone(true) }
            Repeater {
                model: ["08:00", "12:00", "15:00", "18:00", "21:00"]
                delegate: AppGhost { required property string modelData; compact: true; mark: modelData; on: sh.whenTime === modelData; onTapped: { sh.whenTime = modelData; wTime.text = modelData; } }
            }
        }
        Lbl { color: Theme.swaTextValue; text: sh.whenMs ? Qt.formatDateTime(new Date(sh.whenMs), ("dddd d MMMM, " + Prefs.timeFmt)) : qsTr("Pick a day and a time") }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            AppGhost { mark: qsTr("Cancel"); onTapped: sh.whenDone(false) }
            SetButton { text: qsTr("Set"); primary: true; enabled: sh.whenMs > Date.now(); onClicked: sh.whenDone(true) }
        }
    }

    // ════ UNSUBSCRIBE ════
    property var unsub: null                 // {how, url, mailto, listName, from, acct, folder, uid}
    property bool unsubBusy: false
    property string unsubDone: ""
    function showUnsub(u) { sh.unsub = u; sh.unsubBusy = false; sh.unsubDone = ""; }
    function doUnsub() {
        var u = sh.unsub;
        if (!u) return;
        if (u.how === "web") { sh.app.openWeb(u.url); sh.app.closeSheet(); return; }
        sh.unsubBusy = true;
        sh.app.net.run(["unsub", u.acct, u.folder, String(u.uid), "1"], function (r) {
            sh.unsubBusy = false;
            if (r.ok && r.done) { sh.unsubDone = u.how === "oneclick" ? qsTr("Done — the list was told to stop. It can take a few days to stop completely.") : qsTr("Done — the unsubscribe email was sent from your account."); return; }
            if (r.ok && r.how === "web") { sh.unsub = Object.assign({}, u, { how: "web" }); return; }
            sh.unsubDone = r.error || qsTr("That didn't work.");
        });
    }
    ColumnLayout {
        visible: sh.kind === "unsub"
        Layout.fillWidth: true
        spacing: Theme.s3
        Title { text: qsTr("Unsubscribe from %1").arg(sh.unsub ? (sh.unsub.listName || sh.app.who(sh.unsub.from)) : "") }
        Lbl {
            color: Theme.swaTextValue
            text: !sh.unsub ? "" : sh.unsub.how === "oneclick" ? qsTr("This list supports one-click unsubscribe. Mail sends the list's own stop request to %1 — no web page opens and nothing else is sent.").arg(sh.app.hostOf(sh.unsub.url))
                : sh.unsub.how === "mailto" ? qsTr("This list unsubscribes by email. Mail sends one short message to %1 from your account (no copy is kept in Sent).").arg(String(sh.unsub.mailto).replace(/^mailto:/i, "").split("?")[0])
                : qsTr("This list unsubscribes on its web page, which opens in the browser:")
        }
        Text { textFormat: Text.PlainText; visible: !!sh.unsub && sh.unsub.how === "web"; Layout.fillWidth: true; text: sh.unsub ? sh.unsub.url : ""; color: Theme.swaAccInk; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; elide: Text.ElideMiddle; renderType: Theme.textCrisp }
        Lbl { visible: sh.unsubDone.length > 0; color: Theme.swaOkMi; text: sh.unsubDone }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            AppGhost { icon: "shield"; mark: qsTr("Block the sender instead"); visible: !sh.unsubDone.length; onTapped: { sh.app.blockSender(sh.unsub.from.email, true); sh.app.closeSheet(); } }
            Item { Layout.fillWidth: true }
            AppGhost { mark: sh.unsubDone.length ? qsTr("Close") : qsTr("Cancel"); onTapped: sh.app.closeSheet() }
            SetButton {
                visible: !sh.unsubDone.length
                primary: true
                enabled: !sh.unsubBusy
                text: sh.unsubBusy ? qsTr("Working…") : !sh.unsub ? "" : sh.unsub.how === "web" ? qsTr("Open the page") : qsTr("Unsubscribe")
                onClicked: sh.doUnsub()
            }
        }
    }
}
