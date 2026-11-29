pragma ComponentBehavior: Bound
// Nyxus Suxyn — CALCULATOR. Standard, Scientific and Convert in one window, with a history tape, a memory
// stack and the whole keyboard.
//
// WHERE THE MATHS LIVES: CalcEngine.js (parser, formatting, bases) and CalcUnits.js (unit tables). Both are pure
// JavaScript libraries with no process and no network; this file is only the window around them. Their tests run
// under Qt's own JS engine (calc-build/tests, qmltestrunner).
//
// THE WINDOW IS 400 x 720 AND THE KEYPAD IS CUT TO IT. KeyGrid hands every key a WHOLE-PIXEL rectangle (no
// fractional widths, equal gaps, the leftover pixels split evenly left and right) so the pad has no dotted edges.
//
// TYPE: ONE ladder. Inter for words (the window chrome), JetBrains Mono tabular for figures and keys
// (Theme.fNum). Orbitron is not used: its digit 0 is substituted with a capital O, a rounded white square.
//
// CURRENCY has no rates in this system and none are invented here. The Currency tab shows an empty state until a
// feed file appears at ~/.cache/nyxus/rates.json (see CalcUnits.js for the shape); nothing in this file touches
// the network.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "CalcEngine.js" as Eng
import "CalcUnits.js" as Units

AppWindow {
    id: win

    titleText: qsTr("Calculator")
    iconName: "nyxus-calculator"
    subtitleText: win.mode === "convert" ? (win.cvCat.asOf ? win.cvCat.name + " \u00B7 " + win.cvCat.asOf : win.cvCat.name)
                : win.mode === "scientific" ? (win.degrees ? qsTr("DEG") : qsTr("RAD")) : ""
    open: Bus.calculatorOpen
    onDismissed: Bus.calculatorOpen = false

    implicitWidth: 400
    implicitHeight: 720
    minimumSize: Qt.size(380, 640)

    // ── settings ────────────────────────────────────────────────────────────
    readonly property bool degrees: SettingsStore.stringValue("app_calc_angle", "Degrees") !== "Radians"
    readonly property bool group: SettingsStore.boolValue("app_calc_thousands", true)
    readonly property int precision: Math.round(SettingsStore.numberValue("app_calc_precision", 10))
    readonly property bool copyOnEquals: SettingsStore.boolValue("app_calc_copy_on_equals", false)
    readonly property bool keepHistory: SettingsStore.boolValue("app_calc_keep_history", true)
    readonly property int historyMax: Math.round(SettingsStore.numberValue("app_calc_history_max", 100))

    // ── calculator state ────────────────────────────────────────────────────
    property string mode: "standard"          // standard | scientific | convert
    property bool panelOpen: false            // the history / memory panel replaces the keys
    property string panelTab: "history"       // history | memory
    property string expr: ""                  // the sum being typed (internal spelling: × ÷ − ^ π sqrt( ...)
    property string doneExpr: ""              // the sum that produced the answer on screen
    property bool awaiting: false             // "=" was just pressed: the answer is on screen
    property real lastValue: 0                // the last answer (Ans)
    property string lastRaw: ""               // the last answer as plain re-enterable text
    property bool haveAns: false
    property string repeatTail: ""            // "+3" of "2+3": pressing "=" again repeats it
    property string errText: ""               // why the last "=" failed
    property string previewText: ""           // the live answer while typing
    property var tape: []                     // [{ expr, result, raw, at }] newest first
    property var memList: []                  // memory stack, top first
    property bool second: false               // 2nd: inverse trig, 10^x, e^x, cube root, x^3
    property bool hyper: false                // hyp: sinh, cosh, tanh (and their inverses)
    property int baseIdx: 1                   // which integer base the chip shows
    property string flashKey: ""              // the on-screen key a keyboard press lit
    property string notice: ""                // a transient "Copied"
    property int recallIdx: -1                // Up / Down walk through the tape

    // ── converter state ─────────────────────────────────────────────────────
    property var ratesFeed: null              // from ~/.cache/nyxus/rates.json when something provides one
    readonly property var cvCats: Units.categories(win.ratesFeed)
    property string cvCatId: "length"
    property var cvPrefs: ({})                // per category { from, to } the person last chose
    property string cvText: "1"               // what is typed in the FROM box (plain digits, "-" and ".")
    property string cvPick: "to"              // which unit the list below sets: "from" | "to"
    readonly property var cvCat: Units.find(win.cvCats, win.cvCatId) || win.cvCats[0]
    readonly property string cvFrom: win.cvPrefs[win.cvCatId] && Units.unit(win.cvCat, win.cvPrefs[win.cvCatId].from)
                                     ? win.cvPrefs[win.cvCatId].from : win.cvCat.from
    readonly property string cvTo: win.cvPrefs[win.cvCatId] && Units.unit(win.cvCat, win.cvPrefs[win.cvCatId].to)
                                   ? win.cvPrefs[win.cvCatId].to : win.cvCat.to
    readonly property real cvValue: (win.cvText === "" || win.cvText === "-" || win.cvText === ".") ? 0 : Number(win.cvText)
    readonly property var cvResult: Units.convert(win.cvCat, win.cvFrom, win.cvTo, win.cvValue)
    readonly property var cvUnits: win.cvCat.units

    // ── what the display shows ──────────────────────────────────────────────
    readonly property var opts: ({ degrees: win.degrees, ans: win.lastValue })
    readonly property string bigText: win.errText !== "" ? win.errText
                                    : win.awaiting ? Eng.format(win.lastValue, { group: win.group, precision: win.precision })
                                    : win.expr === "" ? "0"
                                    : win.previewText !== "" ? win.previewText : "0"
    readonly property string exprText: win.awaiting ? Eng.pretty(win.doneExpr, win.group) + " ="
                                                    : Eng.pretty(win.expr, win.group)
    // the number the memory keys act on: the answer on screen, else the live preview, else 0
    readonly property real shownValue: {
        if (win.awaiting) return win.lastValue;
        var p = win.expr === "" ? null : Eng.preview(win.expr, win.opts);
        return p ? p.value : 0;
    }
    readonly property var baseRows: Eng.bases(win.shownValue)

    // ── geometry the layout shares ──────────────────────────────────────────
    // Every control face beside a kit button (AppBar, AppSeg, AppGhost, AppStat) draws the kit's own 1 logical px border, so a key
    // and a segment in the same window are the same thickness. (Hairline RULES elsewhere use Theme.hair; this window draws none.)
    readonly property real faceBorder: 1
    readonly property int keyGap: Theme.s3                    // 6: between keys
    readonly property int displayH: win.height >= 700 ? 120 : 104
    readonly property int memH: 28

    // ── small helpers ───────────────────────────────────────────────────────
    function toggleAngle() { SettingsStore.setValue("app_calc_angle", win.degrees ? "Radians" : "Degrees"); }
    function toggleGroup() { SettingsStore.setValue("app_calc_thousands", !win.group); }
    function fmt(v) { return Eng.format(v, { group: win.group, precision: win.precision }); }
    function note(s) { win.notice = s; noticeTimer.restart(); }
    function flash(k) { win.flashKey = k; flashTimer.restart(); }

    function setMode(m) {
        win.startApplied = true;
        if (m === win.mode) return;
        win.mode = m;
        if (m === "convert") win.panelOpen = false;
        win.markDirty();
        padFocus.forceActiveFocus();
    }
    function togglePanel(tab) {
        if (win.mode === "convert") return;
        if (win.panelOpen && win.panelTab === tab) win.panelOpen = false;
        else { win.panelOpen = true; win.panelTab = tab; }
        padFocus.forceActiveFocus();
    }

    // ── the expression editor ───────────────────────────────────────────────
    function refresh() {
        win.errText = "";
        if (win.awaiting) return;
        if (win.expr === "") { win.previewText = ""; return; }
        var p = Eng.preview(win.expr, win.opts);
        if (p) win.previewText = win.fmt(p.value);
    }
    onExprChanged: win.refresh()
    onAwaitingChanged: win.refresh()
    onDegreesChanged: win.refresh()

    function numTail(s) {
        var m = String(s).match(/(?:\d+\.?\d*|\.\d+)(?:E[+\-\u2212]?\d+)?$/);
        return m ? m[0] : "";
    }
    // where the last operand starts: a number, a (...) group with its function name, a constant; -1 if none
    function operandStart(s) {
        s = String(s);
        var end = s.length;
        while (end > 0 && "!%\u00B2\u00B3".indexOf(s.charAt(end - 1)) >= 0) end--;
        if (end === 0) return -1;
        var c = s.charAt(end - 1);
        if (c === ")") {
            var depth = 0, i = end - 1;
            for (; i >= 0; i--) {
                var ch = s.charAt(i);
                if (ch === ")") depth++;
                else if (ch === "(") { depth--; if (depth === 0) break; }
            }
            if (i < 0) return -1;
            while (i > 0 && /[a-z0-9\u221A\u221B]/.test(s.charAt(i - 1))) i--;
            return i;
        }
        var nt = win.numTail(s.slice(0, end));
        if (nt !== "") return end - nt.length;
        if (c === "\u03C0") return end - 1;
        var m = s.slice(0, end).match(/[a-z]+$/);
        return m ? end - m[0].length : -1;
    }
    function lastChar() { return win.expr.length ? win.expr.charAt(win.expr.length - 1) : ""; }
    function endsOperand() {
        var c = win.lastChar();
        return c !== "" && /[0-9.)!%\u00B2\u00B3\u03C0a-z]/.test(c);
    }
    function startNew(s) { win.awaiting = false; win.expr = s; win.recallIdx = -1; }
    // an operator after "=" carries on FROM the answer (2+3 = 5, then × 2 gives 10, not 8)
    function carry() {
        if (win.awaiting) { win.awaiting = false; win.expr = win.haveAns ? win.lastRaw : "0"; }
    }

    function pushDigit(k) {
        if (win.awaiting) { win.startNew(k); return; }
        win.recallIdx = -1;
        var t = win.numTail(win.expr);
        if (t === "0" && k !== ".") { win.expr = win.expr.slice(0, -1) + k; return; }
        if (!win.expr.length || /[)!%\u00B2\u00B3\u03C0]$/.test(win.expr)) {
            win.expr += (win.expr.length ? "\u00D7" : "") + k;       // a digit after ) or π multiplies
            return;
        }
        win.expr += k;
    }
    function pushDot() {
        if (win.awaiting) { win.startNew("0."); return; }
        var t = win.numTail(win.expr);
        if (t !== "") { if (t.indexOf(".") >= 0 || t.indexOf("E") >= 0) return; win.expr += "."; return; }
        win.expr += (win.endsOperand() ? "\u00D7" : "") + "0.";
    }
    function pushOp(k) {
        win.carry();
        var e = win.expr;
        if (e === "") {
            if (k === "\u2212") win.expr = "\u2212";
            else win.expr = (win.haveAns ? "ans" : "0") + k;
            return;
        }
        var last = e.charAt(e.length - 1);
        if (last === "E") { if (k === "+" || k === "\u2212") win.expr += k; return; }
        if (e === "\u2212") return;
        if ("+\u2212\u00D7\u00F7^".indexOf(last) >= 0) {
            if (k === "\u2212" && "\u00D7\u00F7^".indexOf(last) >= 0) { win.expr += k; return; }
            win.expr = e.replace(/[+\u2212\u00D7\u00F7^]+$/, "") + k;
            return;
        }
        if (last === "(" || last === ",") { if (k === "\u2212") win.expr += k; return; }
        win.expr += k;
    }
    function pushLiteral(s) {
        if (win.awaiting) { win.startNew(s); return; }
        win.recallIdx = -1;
        win.expr += s;
    }
    function pushConst(s) {
        if (win.awaiting) { win.startNew(s); return; }
        win.expr += (win.endsOperand() ? "\u00D7" : "") + s;
    }
    function pushFn(k) {
        if (win.awaiting) {
            var arg = win.lastRaw;
            win.startNew(k + arg + ")");
            return;
        }
        win.recallIdx = -1;
        win.expr += (win.endsOperand() ? "\u00D7" : "") + k;
    }
    function pushPost(k) {
        if (win.awaiting) {
            var r = win.lastRaw;
            win.startNew((r.charAt(0) === "-" ? "(" + r + ")" : r) + k);
            return;
        }
        if (win.endsOperand()) win.expr += k;
    }
    function pushInverse() {
        win.carry();
        var s = win.operandStart(win.expr);
        if (s < 0) { if (win.expr === "") win.expr = "1\u00F7("; return; }
        win.expr = win.expr.slice(0, s) + "(1\u00F7" + win.expr.slice(s) + ")";
    }
    function pushSign() {
        if (win.awaiting) win.carry();
        var s = win.operandStart(win.expr);
        if (s < 0) { if (win.expr === "") win.expr = "\u2212"; else if (win.expr === "\u2212") win.expr = ""; return; }
        var before = s > 0 ? win.expr.charAt(s - 1) : "";
        var beforeThat = s > 1 ? win.expr.charAt(s - 2) : "";
        if (before === "\u2212" && (s === 1 || "(+\u2212\u00D7\u00F7^,E".indexOf(beforeThat) >= 0))
            win.expr = win.expr.slice(0, s - 1) + win.expr.slice(s);
        else win.expr = win.expr.slice(0, s) + "\u2212" + win.expr.slice(s);
    }
    function pushClose() {
        if (win.awaiting) return;
        if (Eng.openParens(win.expr) > 0 && !/[(+\u2212\u00D7\u00F7^,]$/.test(win.expr)) win.expr += ")";
    }
    function pushComma() {
        // "," is the decimal point unless the innermost open "(" belongs to a function (ncr(5,2))
        var depth = 0, inFn = false;
        for (var i = win.expr.length - 1; i >= 0; i--) {
            var ch = win.expr.charAt(i);
            if (ch === ")") depth++;
            else if (ch === "(") {
                if (depth === 0) { inFn = i > 0 && /[a-z0-9]/.test(win.expr.charAt(i - 1)); break; }
                depth--;
            }
        }
        if (inFn && win.endsOperand()) win.expr += ",";
        else win.pushDot();
    }

    function press(k) {
        win.flash(k);
        win.errText = "";
        if (win.mode === "convert") { win.cvPress(k); return; }
        if (k === "C") { win.expr = ""; win.doneExpr = ""; win.awaiting = false; win.previewText = ""; win.recallIdx = -1; return; }
        if (k === "=") { win.evaluateNow(); return; }
        if (k === "\u232B") {
            win.awaiting = false;
            win.expr = Eng.backspace(win.expr);
            return;
        }
        if (k === "\u00B1") { win.pushSign(); return; }
        if (k.length === 1 && k >= "0" && k <= "9") { win.pushDigit(k); return; }
        if (k === ".") { win.pushDot(); return; }
        if (k === ",") { win.pushComma(); return; }
        if ("+\u2212\u00D7\u00F7^".indexOf(k) >= 0 && k.length === 1) { win.pushOp(k); return; }
        if (k === "(") { if (win.awaiting) win.startNew("("); else win.expr += (win.numTail(win.expr) !== "" || /[)!%\u00B2\u00B3\u03C0]$/.test(win.expr) ? "\u00D7" : "") + "("; return; }
        if (k === ")") { win.pushClose(); return; }
        if (k === "%" || k === "!" || k === "\u00B2" || k === "\u00B3") { win.pushPost(k); return; }
        if (k === "E") {
            if (!win.awaiting && /\d$/.test(win.expr) && win.numTail(win.expr).indexOf("E") < 0) win.expr += "E";
            return;
        }
        if (k === "\u03C0" || k === "e" || k === "ans") { win.pushConst(k); return; }
        if (k === " mod ") { win.carry(); if (win.endsOperand()) win.expr += k; return; }
        if (k === "inv") { win.pushInverse(); return; }
        if (/[a-z0-9\u221A\u221B]+\($/.test(k)) { win.pushFn(k); return; }
        if (k === "10^" || k === "e^") { win.pushConst(k.slice(0, -1)); win.expr += "^"; return; }
        win.pushLiteral(k);
    }

    function backspace() { win.press("\u232B"); }
    // the scientific block's own keys: 2nd and hyp only change what the other keys mean
    function sciKey(k) {
        if (k === "2nd") { win.second = !win.second; return; }
        if (k === "hyp") { win.hyper = !win.hyper; return; }
        win.press(k);
    }
    // test hooks (the harness drives these; nothing in the window calls them)
    function dump() {
        return JSON.stringify({ expr: win.expr, big: win.bigText, line: win.exprText, awaiting: win.awaiting, err: win.errText,
                                mem: win.memList, tape: win.tape.length, mode: win.mode,
                                cv: { cat: win.cvCatId, from: win.cvFrom, to: win.cvTo, text: win.cvText,
                                      result: win.cvResult === null ? null : win.fmt(win.cvResult), rows: win.cvUnits.length } });
    }
    // feeds text through the real keyboard handler, one character at a time ("\n" is Return)
    function typeText(str) {
        for (var i = 0; i < str.length; i++) {
            var c = str.charAt(i);
            var ev = { text: c === "\n" ? "" : c, key: c === "\n" ? Qt.Key_Return : 0, modifiers: 0, accepted: false };
            win.handleKey(ev);
        }
    }
    function resetAll() {
        win.expr = ""; win.doneExpr = ""; win.awaiting = false; win.previewText = ""; win.errText = ""; win.haveAns = false;
        win.lastValue = 0; win.lastRaw = ""; win.repeatTail = ""; win.memList = []; win.tape = []; win.second = false; win.hyper = false;
        win.cvText = "1"; win.mode = "standard"; win.panelOpen = false;
    }
    function recall(delta) {
        if (win.tape.length === 0) return;
        var i = win.recallIdx + delta;
        if (i < 0) { win.recallIdx = -1; win.startNew(""); return; }
        if (i >= win.tape.length) i = win.tape.length - 1;
        win.recallIdx = i;
        win.awaiting = false;
        win.expr = win.tape[i].expr;
    }

    function evaluateNow() {
        if (win.awaiting && win.repeatTail !== "") {
            // "=" again repeats the last step: 2+3 = 5, = 8, = 11 ...
            var again = win.lastRaw + win.repeatTail;
            var rr = Eng.evaluate(again, win.opts);
            if (rr.ok) { win.record(again, rr.value, false); return; }
        }
        var e = win.expr.replace(/E[+\-\u2212]?$/, "");
        if (e.length === 0) return;
        var r = Eng.evaluate(e, win.opts);
        if (!r.ok) { win.errText = r.error; win.awaiting = false; return; }
        if (r.empty) return;
        var tail = Eng.openParens(e) === 0 ? e.match(/([+\u2212\u00D7\u00F7])(\d+\.?\d*(?:E[+\-\u2212]?\d+)?)$/) : null;
        win.record(e, r.value, true, tail ? tail[0] : "");
    }
    function record(e, value, fresh, tail) {
        var raw = Eng.raw(value);
        win.doneExpr = e;
        win.expr = fresh ? e : win.expr;
        win.lastValue = value;
        win.lastRaw = raw;
        win.haveAns = true;
        win.awaiting = true;
        win.recallIdx = -1;
        if (fresh) win.repeatTail = tail || "";
        var next = win.tape.slice();
        next.unshift({ expr: e, result: win.fmt(value), raw: raw, at: Date.now() });
        var cap = Math.max(10, win.historyMax);
        if (next.length > cap) next = next.slice(0, cap);
        win.tape = next;
        win.markDirty();
        if (win.copyOnEquals) Quickshell.execDetached(["wl-copy", "-n", "--", win.fmt(value)]);
    }

    // ── memory ──────────────────────────────────────────────────────────────
    function mem(op) {
        var v = win.shownValue;
        var m = win.memList.slice();
        if (op === "MC") m = [];
        else if (op === "MS") m.unshift(v);
        else if (op === "M+") { if (m.length) m[0] = Number((m[0] + v).toPrecision(15)); else m.unshift(v); }
        else if (op === "M\u2212" || op === "M-") { if (m.length) m[0] = Number((m[0] - v).toPrecision(15)); else m.unshift(-v); }
        else if (op === "MR") {
            if (m.length === 0) return;
            win.recallValue(m[0]);
            return;
        }
        win.memList = m;
        win.markDirty();
        win.flash(op);
    }
    function recallValue(v) {
        var raw = Eng.raw(v);
        if (win.mode === "convert") { win.cvText = raw.replace("E-", "e-").replace("E", "e"); return; }
        if (win.awaiting) win.startNew(raw);
        else win.expr += (win.endsOperand() ? "\u00D7" : "") + (v < 0 ? "(" + raw + ")" : raw);
    }
    function memSlot(i, op) {
        var m = win.memList.slice();
        if (i < 0 || i >= m.length) return;
        var v = win.shownValue;
        if (op === "MC") m.splice(i, 1);
        else if (op === "M+") m[i] = Number((m[i] + v).toPrecision(15));
        else if (op === "M\u2212") m[i] = Number((m[i] - v).toPrecision(15));
        win.memList = m;
        win.markDirty();
    }

    // ── history ─────────────────────────────────────────────────────────────
    function reuse(raw) {
        if (!raw || !String(raw).length) return;
        if (win.mode === "convert") { win.cvText = String(raw); return; }
        if (win.awaiting) win.startNew(String(raw));
        else win.expr += (win.endsOperand() ? "\u00D7" : "") + String(raw);
        win.panelOpen = false;
    }
    function editSum(e) {
        if (win.mode === "convert") win.mode = "standard";
        win.startNew(String(e));
        win.panelOpen = false;
    }
    function dropTape(i) {
        var t = win.tape.slice();
        t.splice(i, 1);
        win.tape = t;
        win.markDirty();
    }
    function clearTape() { win.tape = []; win.markDirty(); }

    // ── clipboard ───────────────────────────────────────────────────────────
    function copyText(t) {
        Quickshell.execDetached(["wl-copy", "-n", "--", String(t)]);
        win.note(qsTr("Copied"));
    }
    function copyResult() {
        if (win.mode === "convert") {
            if (win.cvResult !== null) win.copyText(Eng.raw(win.cvResult));
            return;
        }
        var t = win.awaiting ? win.lastRaw : (win.shownValue !== 0 || win.expr !== "" ? Eng.raw(win.shownValue) : "0");
        win.copyText(t);
    }
    function pasteNumber() {
        pasteProc.running = false;
        pasteProc.running = true;
    }
    function acceptPaste(raw) {
        var t = String(raw).trim().replace(/(\d),(?=\d{3}(?!\d))/g, "$1");
        if (t.length === 0 || t.length > 200) return;
        if (win.mode === "convert") {
            if (/^-?\d*\.?\d+$/.test(t.replace(/\u2212/g, "-"))) { win.cvText = t.replace(/\u2212/g, "-"); }
            return;
        }
        if (!Eng.evaluate(t, win.opts).ok && !Eng.preview(t, win.opts)) return;
        if (win.awaiting) win.startNew(t);
        else win.expr += t;
    }

    // ── keyboard ────────────────────────────────────────────────────────────
    function handleKey(e) {
        var t = e.text;
        var ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        var shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        if (ctrl) {
            switch (e.key) {
            case Qt.Key_C: win.copyResult(); break;
            case Qt.Key_V: win.pasteNumber(); break;
            case Qt.Key_W: case Qt.Key_Q: win.dismiss(); break;
            case Qt.Key_H: win.togglePanel("history"); break;
            case Qt.Key_M: win.mem(shift ? "M\u2212" : "MS"); break;
            case Qt.Key_P: win.mem("M+"); break;
            case Qt.Key_L: win.mem("MC"); break;
            case Qt.Key_R: win.mem("MR"); break;
            case Qt.Key_D: win.toggleAngle(); break;
            case Qt.Key_G: win.toggleGroup(); break;
            case Qt.Key_S: if (win.mode === "convert") win.cvSwap(); break;
            case Qt.Key_1: win.setMode("standard"); break;
            case Qt.Key_2: win.setMode("scientific"); break;
            case Qt.Key_3: win.setMode("convert"); break;
            default: return;
            }
            e.accepted = true;
            return;
        }
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { win.press("="); e.accepted = true; return; }
        if (e.key === Qt.Key_Escape) {
            if (win.panelOpen) win.panelOpen = false; else win.press("C");
            e.accepted = true; return;
        }
        if (e.key === Qt.Key_Delete) { win.press("C"); e.accepted = true; return; }
        if (e.key === Qt.Key_Backspace) { win.press("\u232B"); e.accepted = true; return; }
        if (e.key === Qt.Key_F9) { win.press("\u00B1"); e.accepted = true; return; }
        if (e.key === Qt.Key_Up) { if (win.mode !== "convert") { win.recall(1); e.accepted = true; } return; }
        if (e.key === Qt.Key_Down) { if (win.mode !== "convert") { win.recall(-1); e.accepted = true; } return; }
        if (t.length !== 1) return;
        if (win.mode === "convert") {
            if ("0123456789.".indexOf(t) >= 0) win.press(t);
            else if (t === ",") win.press(".");
            else if (t === "-" || t === "\u2212") win.press("\u00B1");
            else return;
            e.accepted = true;
            return;
        }
        if (t === "x" || t === "X") {
            if (win.endsOperand() && !/[a-z]$/.test(win.expr)) win.press("\u00D7"); else win.pushLiteral("x");
        }
        else if (t === "*" || t === "\u00D7") win.press("\u00D7");
        else if (t === "/" || t === "\u00F7") win.press("\u00F7");
        else if (t === "-" || t === "\u2212") win.press("\u2212");
        else if (t === ",") win.press(",");
        else if (t === "\u03C0") win.press("\u03C0");
        else if (t === "\u221A") win.press("\u221A(");
        else if (t === "\u00B2" || t === "\u00B3") win.press(t);
        else if ("0123456789.+^()%!=E".indexOf(t) >= 0) win.press(t);
        else if (/[a-z]/.test(t)) { win.errText = ""; win.pushLiteral(t); }
        else return;
        e.accepted = true;
    }

    // ── conversion ──────────────────────────────────────────────────────────
    function cvPress(k) {
        var t = win.cvText;
        if (k === "C") { win.cvText = ""; return; }
        if (k === "\u232B") { win.cvText = t.slice(0, -1); return; }
        if (k === "\u00B1") { win.cvText = t.charAt(0) === "-" ? t.slice(1) : (t === "" ? "-" : "-" + t); return; }
        if (k === ".") { if (t.indexOf(".") < 0) win.cvText = (t === "" || t === "-" ? t + "0" : t) + "."; return; }
        if (k.length === 1 && k >= "0" && k <= "9") {
            var digits = t.replace(/[^0-9]/g, "").length;
            if (digits >= 15) return;
            if (t === "0") win.cvText = k;
            else if (t === "-0") win.cvText = "-" + k;
            else win.cvText = t + k;
        }
    }
    function cvSelectCat(id) {
        if (id === win.cvCatId) return;
        win.cvCatId = id;
        win.markDirty();
        padFocus.forceActiveFocus();
    }
    function cvSetUnit(side, id) {
        var p = {};
        for (var k in win.cvPrefs) p[k] = win.cvPrefs[k];
        var cur = { from: win.cvFrom, to: win.cvTo };
        cur[side] = id;
        p[win.cvCatId] = cur;
        win.cvPrefs = p;
        win.markDirty();
    }
    function cvSwap() {
        var f = win.cvFrom, t = win.cvTo, r = win.cvResult;
        var p = {};
        for (var k in win.cvPrefs) p[k] = win.cvPrefs[k];
        p[win.cvCatId] = { from: t, to: f };
        win.cvPrefs = p;
        if (r !== null && isFinite(r)) win.cvText = Eng.raw(r).replace("E-", "e-").replace("E", "e");
        win.markDirty();
    }
    function cvPrettyInput() {
        if (win.cvText === "") return "0";
        if (win.cvText.indexOf("e") >= 0) return win.fmt(win.cvValue);
        var neg = win.cvText.charAt(0) === "-";
        var body = neg ? win.cvText.slice(1) : win.cvText;
        var parts = body.split(".");
        var ip = win.group ? Eng.pretty(parts[0] === "" ? "0" : parts[0], true) : (parts[0] === "" ? "0" : parts[0]);
        return (neg ? "\u2212" : "") + ip + (parts.length > 1 ? "." + parts[1] : "");
    }
    function unitName(id) { var u = Units.unit(win.cvCat, id); return u ? u.sym : id; }

    // ── what the panel header reports ───────────────────────────────────────
    function shortFmt(v) {
        var a = Math.abs(v);
        if (a >= 1e8 || (a !== 0 && a < 1e-4)) {
            var m = v.toExponential(2).split("e");
            var mant = m[0].replace(/0+$/, "").replace(/\.$/, "");
            return mant.replace("-", "\u2212") + "E" + (Number(m[1]) < 0 ? "\u2212" : "") + Math.abs(Number(m[1]));
        }
        return Eng.format(v, { group: win.group, precision: 6 });
    }
    readonly property var panelStats: {
        if (win.panelTab === "memory") {
            var m = win.memList, sum = 0;
            for (var i = 0; i < m.length; i++) sum += m[i];
            return [
                { label: qsTr("Slots"), value: String(m.length) },
                { label: qsTr("Top"), value: m.length ? win.shortFmt(m[0]) : "" },
                { label: qsTr("Total"), value: m.length ? win.shortFmt(sum) : "" }
            ];
        }
        var t = win.tape, hi = null, lo = null;
        for (var j = 0; j < t.length; j++) {
            var v = Number(String(t[j].raw).replace("E", "e"));
            if (!isFinite(v)) continue;
            if (hi === null || v > hi) hi = v;
            if (lo === null || v < lo) lo = v;
        }
        return [
            { label: qsTr("Entries"), value: String(t.length) },
            { label: qsTr("Largest"), value: hi === null ? "" : win.shortFmt(hi) },
            { label: qsTr("Smallest"), value: lo === null ? "" : win.shortFmt(lo) }
        ];
    }

    // ── saving and loading what should outlive the window ────────────────────
    function statePath() { return (Quickshell.env("HOME") || "") + "/.local/state/nyxus/calculator.json"; }
    function markDirty() { saveTimer.restart(); }
    function writeState() {
        var doc = {
            v: 1,
            mode: win.mode,
            cat: win.cvCatId,
            prefs: win.cvPrefs,
            mem: win.memList,
            tape: win.keepHistory ? win.tape.slice(0, Math.max(10, win.historyMax)) : []
        };
        stateFile.setText(JSON.stringify(doc));
    }
    property string lastMode: "standard"
    property bool startApplied: false
    function applyStartMode() {
        var start = SettingsStore.stringValue("app_calc_start_mode", "Last used");
        win.mode = start === "Standard" ? "standard" : start === "Scientific" ? "scientific"
                 : start === "Convert" ? "convert" : win.lastMode;
        win.startApplied = true;
    }
    function readState(text) {
        var d;
        try { d = JSON.parse(text); } catch (e) { return; }
        if (!d || d.v !== 1) return;
        if (d.mode === "standard" || d.mode === "scientific" || d.mode === "convert") win.lastMode = d.mode;
        if (!win.startApplied) win.applyStartMode();
        if (typeof d.cat === "string") win.cvCatId = d.cat;
        if (d.prefs && typeof d.prefs === "object") win.cvPrefs = d.prefs;
        if (Array.isArray(d.mem)) win.memList = d.mem.filter(function (x) { return typeof x === "number" && isFinite(x); });
        if (Array.isArray(d.tape) && win.keepHistory)
            win.tape = d.tape.filter(function (x) { return x && typeof x.expr === "string" && typeof x.result === "string"; })
                             .map(function (x) { return { expr: x.expr, result: x.result, raw: String(x.raw || ""), at: Number(x.at || 0) }; });
    }

    Timer { id: startTimer; interval: 300; onTriggered: if (!win.startApplied) win.applyStartMode() }
    Component.onCompleted: {
        startTimer.start();
        Quickshell.execDetached(["mkdir", "-p", (Quickshell.env("HOME") || "") + "/.local/state/nyxus", (Quickshell.env("HOME") || "") + "/.cache/nyxus"]);
    }
    onVisibleChanged: if (win.visible) padFocus.forceActiveFocus()

    FileView {
        id: stateFile
        path: win.statePath()
        printErrors: false
        atomicWrites: true
        onLoaded: win.readState(stateFile.text())
    }
    // a rates feed, if something puts one here. Nothing in this window fetches it.
    FileView {
        id: ratesFile
        path: (Quickshell.env("HOME") || "") + "/.cache/nyxus/rates.json"
        printErrors: false
        watchChanges: true
        onFileChanged: ratesFile.reload()
        onLoaded: {
            var d;
            try { d = JSON.parse(ratesFile.text()); } catch (e) { win.ratesFeed = null; return; }
            win.ratesFeed = d && d.base && d.rates ? d : null;
        }
        onLoadFailed: win.ratesFeed = null
    }
    Timer { id: saveTimer; interval: 700; onTriggered: win.writeState() }
    Timer { id: flashTimer; interval: 140; onTriggered: win.flashKey = "" }
    Timer { id: noticeTimer; interval: 1400; onTriggered: win.notice = "" }

    IpcHandler {
        target: "calculator"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.calculatorOpen = true;
            return "calculator";
        }
        function dismiss(): string {
            Bus.calculatorOpen = false;
            return "hidden";
        }
        // test hooks
        function press(k: string): string { win.press(k); return win.expr + " | " + win.bigText; }
        function back(): string { win.backspace(); return win.expr; }
        function copy(): string { win.copyResult(); return "copied " + win.lastRaw; }
        function paste(): string { win.pasteNumber(); return "pasting"; }
        function reuse(raw: string): string { win.reuse(raw); return win.expr; }
        function mode(m: string): string { win.setMode(m); return win.mode; }
        function state(): string { return win.expr + " | " + win.bigText + " | raw=" + win.lastRaw + " | tape=" + win.tape.length + " | mem=" + win.memList.length; }
    }

    Process {
        id: pasteProc
        running: false
        command: ["wl-paste", "-n"]
        stdout: StdioCollector {
            onStreamFinished: win.acceptPaste(this.text)
        }
    }

    // ═════════════ components (direct children of the root: see suxyn-inline-root-check) ═════════════

    // A key. The grid gives it a whole-pixel rectangle; it draws the shell's own control face.
    //   digit  the shell button face           op    same face, accent label        fun   the quieter tile face
    //   equals the chosen-segment accent face  chip  a segment (on = chosen)        mem   a flat text key
    component CalcKey: Item {
        id: key
        property string caption: ""
        property string role: "digit"
        property bool on: false
        property bool lit: false                    // a keyboard press lit this key
        property bool dim: false
        property int fontPx: Theme.typePx(22)
        signal tapped()

        readonly property real bw: 1                // the kit's control border: SetButton, AppSeg and AppStat all draw 1 logical px
        readonly property bool hot: keyHov.hovered || tap.pressed || key.lit
        readonly property bool flat: key.role === "mem"
        readonly property bool soft: key.role === "fun" || key.role === "aux"
        readonly property bool prize: key.role === "equals"
        readonly property int rad: key.role === "chip" || key.role === "mem" ? Theme.r1
                                 : key.height <= 40 ? Theme.r1 : Theme.r2

        SmoothRect {
            id: face
            anchors.fill: parent
            radius: key.rad
            visible: !key.flat
            color: key.prize || key.on ? Theme.soften(Theme.accent, 0.30)
                 : key.soft ? Theme.soften(Theme.text, Theme.aFaint)
                 : key.role === "chip" ? Theme.soften(Theme.textDim, 0.08)
                 : Theme.soften(Theme.textDim, Theme.aWash)
            border.width: key.bw
            border.color: key.prize || key.on ? Theme.soften(Theme.accent, 0.9)
                        : key.soft ? Theme.soften(Theme.lookSeam, key.hot ? Theme.aFocus : Theme.aRule)
                        : Theme.soften(Theme.lookSeam, key.hot ? Theme.aFocus : Theme.aStrong)
            opacity: key.dim ? 0.4 : 1
        }
        HoverWash {
            anchors.fill: parent
            radius: key.rad
            hovered: keyHov.hovered && !key.dim
            pressed: tap.pressed || key.lit
        }
        Text {
            anchors.centerIn: parent
            text: key.caption
            color: key.role === "op" ? Theme.accent
                 : key.flat ? (key.dim ? Theme.textDim : Theme.textMuted)
                 : key.role === "aux" ? Theme.textMuted
                 : Theme.text
            opacity: key.dim ? 0.5 : 1
            font.family: Theme.fNum
            font.pixelSize: key.flat || key.role === "chip" ? Theme.tLabel : key.fontPx
            font.weight: key.prize || key.on ? Font.DemiBold : Font.Medium
            renderType: Theme.textCrisp
        }
        HoverHandler { id: keyHov; enabled: !key.dim; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; enabled: !key.dim; onTapped: key.tapped() }
    }

    // A grid of keys on whole pixels. `model` = [{ k, cap, role?, span?, on?, dim?, px? }]. Cells are integer
    // sized with equal gaps; the leftover pixels are split evenly on both sides so the pad is centred.
    component KeyGrid: Item {
        id: kg
        property var model: []
        property int columns: 4
        property int gap: Theme.s3
        property string lit: ""
        signal pressed(string k)

        readonly property var cells: {
            var m = kg.model || [], out = [], r = 0, c = 0, cols = kg.columns;
            for (var i = 0; i < m.length; i++) {
                var span = m[i].span || 1;
                if (c + span > cols) { r++; c = 0; }
                out.push({ e: m[i], r: r, c: c, span: span });
                c += span;
                if (c >= cols) { r++; c = 0; }
            }
            var rows = c === 0 ? r : r + 1;
            var W = kg.width, H = kg.height, g = kg.gap, cg = g;
            // the column gap is the largest one (up to `gap`) that makes the columns fill the width EXACTLY,
            // so a 5-column block and a 4-column block share the same left and right edges
            for (var t = g; t >= 1; t--)
                if ((W - (cols - 1) * t) % cols === 0) { cg = t; break; }
            var cw = Math.max(1, Math.floor((W - (cols - 1) * cg) / cols));
            var ch = Math.max(1, Math.floor((H - (Math.max(1, rows) - 1) * g) / Math.max(1, rows)));
            var x0 = Math.floor((W - (cols * cw + (cols - 1) * cg)) / 2);
            var y0 = Math.floor((H - (Math.max(1, rows) * ch + (Math.max(1, rows) - 1) * g)) / 2);
            for (var j = 0; j < out.length; j++) {
                var o = out[j];
                o.x = Theme.px(x0 + o.c * (cw + cg));
                o.y = Theme.px(y0 + o.r * (ch + g));
                o.w = Theme.px(x0 + o.c * (cw + cg) + o.span * cw + (o.span - 1) * cg) - o.x;
                o.h = Theme.px(y0 + o.r * (ch + g) + ch) - o.y;
            }
            return out;
        }

        Repeater {
            model: kg.cells
            delegate: CalcKey {
                required property var modelData
                x: modelData.x
                y: modelData.y
                width: modelData.w
                height: modelData.h
                caption: modelData.e.cap !== undefined ? modelData.e.cap : modelData.e.k
                role: modelData.e.role || "digit"
                on: modelData.e.on === true
                dim: modelData.e.dim === true
                fontPx: modelData.e.px !== undefined ? modelData.e.px : Theme.typePx(22)
                lit: kg.lit !== "" && kg.lit === modelData.e.k
                onTapped: kg.pressed(modelData.e.k)
            }
        }
    }

    // A small toggle in the display's top row.
    component DispChip: Item {
        id: chip
        property string text: ""
        property bool on: false
        property bool quiet: false
        signal tapped()
        readonly property real bw: 1                // the kit's control border (see CalcKey)
        implicitWidth: Theme.up4(label.implicitWidth + 2 * Theme.s4)
        implicitHeight: 22
        SmoothRect {
            anchors.fill: parent
            radius: Theme.r1
            color: chip.on ? Theme.soften(Theme.accent, 0.30) : chip.quiet ? "transparent" : Theme.soften(Theme.textDim, 0.08)
            border.width: chip.bw
            border.color: chip.on ? Theme.soften(Theme.accent, 0.9)
                        : chip.quiet ? "transparent" : Theme.soften(Theme.lookSeam, chipHov.hovered ? Theme.aFocus : 0.6)
        }
        HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: chipHov.hovered && !chip.quiet; pressed: chipTap.pressed }
        Text {
            id: label
            anchors.centerIn: parent
            width: Math.min(implicitWidth, chip.width - 2 * Theme.s4)
            elide: Text.ElideMiddle
            text: chip.text
            color: chip.on ? Theme.text : Theme.textMuted
            font.family: Theme.fNum
            font.pixelSize: Theme.tCaption + 1
            font.weight: chip.on ? Font.DemiBold : Font.Medium
            font.letterSpacing: Theme.trackLabel * 0.5
            renderType: Theme.textCrisp
        }
        HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: chipTap; onTapped: chip.tapped() }
    }

    // A row of the kit's AppStat tiles that fills the width EXACTLY: whole-pixel widths (the leftover pixels go one each
    // to the first tiles) with the kit's s4 gap, so the strip is flush with the rows under it.
    component StatStrip: Item {
        id: strip
        property var model: []
        readonly property int count: Math.max(1, (strip.model || []).length)
        readonly property int base: Math.floor((strip.width - (strip.count - 1) * Theme.s4) / strip.count)
        readonly property int extra: strip.width - (strip.count - 1) * Theme.s4 - strip.base * strip.count
        implicitHeight: Theme.up4(2 * Theme.s4 + Theme.lhLabel + Theme.s2 + Theme.lhTitle)     // an AppStat tile's own height
        height: implicitHeight
        Repeater {
            model: strip.model
            delegate: AppStat {
                required property var modelData
                required property int index
                x: index * (strip.base + Theme.s4) + Math.min(index, strip.extra)
                width: strip.base + (index < strip.extra ? 1 : 0)
                height: strip.height
                label: modelData.label
                value: modelData.value
                unit: modelData.unit === undefined ? "" : modelData.unit
                level: modelData.level === undefined ? 0 : modelData.level
            }
        }
    }

    // ═════════════ the window ═════════════
    Item {
        id: padFocus
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (e) { win.handleKey(e); }

        ColumnLayout {
            id: page
            anchors.fill: parent
            spacing: Theme.s4

            // ── mode bar ────────────────────────────────────────────────────
            AppBar {
                Layout.fillWidth: true
                AppSeg {
                    small: win.width < 400
                    options: [
                        { value: "standard", label: qsTr("Standard") },
                        { value: "scientific", label: qsTr("Scientific") },
                        { value: "convert", label: qsTr("Convert") }
                    ]
                    value: win.mode
                    onSelected: function (v) { win.setMode(v); }
                }
                trailing: [
                    AppGhost {
                        icon: "history"
                        on: win.panelOpen
                        enabled: win.mode !== "convert"
                        onTapped: win.togglePanel("history")
                    }
                ]
            }

            // ── display (standard / scientific) ─────────────────────────────
            Item {
                id: display
                Layout.fillWidth: true
                Layout.preferredHeight: win.displayH
                visible: win.mode !== "convert"

                StartSlab {
                    anchors.fill: parent
                    cornerRadius: Theme.r2
                    level: 1
                    floorOn: true
                    ground: Theme.elevated
                }

                RowLayout {
                    id: chipRow
                    x: Theme.s5
                    y: Theme.s4
                    width: parent.width - 2 * Theme.s5
                    height: 22
                    spacing: Theme.s3
                    DispChip { text: win.degrees ? qsTr("DEG") : qsTr("RAD"); onTapped: win.toggleAngle() }
                    DispChip { text: "1,000"; on: win.group; onTapped: win.toggleGroup() }
                    DispChip {
                        visible: win.memList.length > 0
                        text: win.memList.length > 1 ? "M " + win.memList.length : "M"
                        on: true
                        onTapped: win.togglePanel("memory")
                    }
                    DispChip {
                        visible: win.mode === "scientific" && win.baseRows.length > 0
                        text: win.baseRows.length ? win.baseRows[win.baseIdx].k + " " + win.baseRows[win.baseIdx].v : ""
                        onTapped: win.baseIdx = (win.baseIdx + 1) % 4
                        Layout.maximumWidth: 150
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: win.notice
                        visible: win.notice !== ""
                        color: Theme.textMuted
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                    DispChip { text: qsTr("COPY"); quiet: true; onTapped: win.copyResult() }
                }

                Text {
                    id: exprLine
                    x: Theme.s5
                    y: chipRow.y + chipRow.height + Theme.s3
                    width: parent.width - 2 * Theme.s5
                    height: 22
                    text: win.exprText === "" ? " " : win.exprText
                    color: win.awaiting ? Theme.textMuted : Theme.text
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tHead
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideLeft
                    maximumLineCount: 1
                    wrapMode: Text.NoWrap
                    renderType: Theme.textCrisp
                }
                Text {
                    id: bigLine
                    x: Theme.s5
                    y: exprLine.y + exprLine.height + Theme.s2
                    width: parent.width - 2 * Theme.s5
                    height: parent.height - y - Theme.s4
                    text: win.bigText
                    color: win.errText !== "" ? Theme.danger : win.awaiting ? Theme.text : Theme.textMuted
                    font.family: Theme.fNum
                    font.pixelSize: win.errText !== "" ? Theme.tTitle : Theme.typePx(38)
                    font.weight: Font.Medium
                    font.features: ({ "tnum": 1 })
                    fontSizeMode: Text.Fit
                    minimumPixelSize: Theme.tBody
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    maximumLineCount: 1
                    wrapMode: Text.NoWrap
                    renderType: Theme.textCrisp
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: Menu.openAtPointer([
                        { label: qsTr("Copy the answer"), action: function () { win.copyResult(); } },
                        { label: qsTr("Copy the sum"), action: function () { win.copyText(win.expr !== "" ? win.expr : win.doneExpr); } },
                        { label: qsTr("Paste"), action: function () { win.pasteNumber(); } }
                    ], null, qsTr("Display"), 0, 0)
                }
            }

            // ── memory row ──────────────────────────────────────────────────
            Item {
                id: memRow
                Layout.fillWidth: true
                Layout.preferredHeight: win.memH
                visible: win.mode !== "convert" && !win.panelOpen
                KeyGrid {
                    anchors.fill: parent
                    columns: 6
                    gap: Theme.s2
                    lit: win.flashKey
                    model: [
                        { k: "MC", role: "mem", dim: win.memList.length === 0 },
                        { k: "MR", role: "mem", dim: win.memList.length === 0 },
                        { k: "M+", role: "mem" },
                        { k: "M\u2212", role: "mem" },
                        { k: "MS", role: "mem" },
                        { k: "M\u25BE", cap: qsTr("MEM"), role: "mem", dim: win.memList.length === 0 }
                    ]
                    onPressed: function (k) {
                        if (k === "M\u25BE") win.togglePanel("memory"); else win.mem(k);
                    }
                }
            }

            // ── the working area: keys, panel, or converter ─────────────────
            Item {
                id: area
                Layout.fillWidth: true
                Layout.fillHeight: true

                // standard / scientific keys
                Item {
                    id: keysArea
                    anchors.fill: parent
                    visible: win.mode !== "convert" && !win.panelOpen

                    readonly property bool sci: win.mode === "scientific"
                    // a function key is the shell's one button height (32); in a short window it gives up height
                    // before the digit keys do (they keep at least 36)
                    readonly property int sciRowH: Math.max(24, Math.min(Theme.instBtnH,
                        Math.floor((keysArea.height - Theme.s4 - (5 * 36 + 4 * win.keyGap) - 3 * win.keyGap) / 4)))
                    readonly property int sciH: 4 * keysArea.sciRowH + 3 * win.keyGap

                    KeyGrid {
                        id: sciGrid
                        visible: keysArea.sci
                        width: parent.width
                        height: keysArea.sciH
                        columns: 5
                        gap: Theme.s3
                        lit: win.flashKey
                        model: {
                            var s = win.second, h = win.hyper;
                            function trig(n) {
                                var name = (s ? "a" : "") + n + (h ? "h" : "");
                                return { k: name + "(", cap: name, role: "fun", px: Theme.tBody };
                            }
                            return [
                                { k: "2nd", cap: "2nd", role: "fun", on: s, px: Theme.tBody },
                                { k: "\u03C0", cap: "\u03C0", role: "fun", px: Theme.tHead },
                                { k: "e", cap: "e", role: "fun", px: Theme.tHead },
                                { k: "(", cap: "(", role: "fun", px: Theme.tHead },
                                { k: ")", cap: ")", role: "fun", px: Theme.tHead },
                                trig("sin"), trig("cos"), trig("tan"),
                                { k: "!", cap: "n!", role: "fun", px: Theme.tBody },
                                { k: "inv", cap: "1/x", role: "fun", px: Theme.tBody },
                                s ? { k: "10^", cap: "10\u02E3", role: "fun", px: Theme.tBody }
                                  : { k: "log(", cap: "log", role: "fun", px: Theme.tBody },
                                s ? { k: "e^", cap: "e\u02E3", role: "fun", px: Theme.tBody }
                                  : { k: "ln(", cap: "ln", role: "fun", px: Theme.tBody },
                                s ? { k: "\u221B(", cap: "\u221B", role: "fun", px: Theme.tBody }
                                  : { k: "\u221A(", cap: "\u221A", role: "fun", px: Theme.tBody },
                                s ? { k: "\u00B3", cap: "x\u00B3", role: "fun", px: Theme.tBody }
                                  : { k: "\u00B2", cap: "x\u00B2", role: "fun", px: Theme.tBody },
                                { k: "^", cap: "x\u02B8", role: "fun", px: Theme.tBody },
                                { k: "hyp", cap: "hyp", role: "fun", on: h, px: Theme.tBody },
                                { k: "abs(", cap: "|x|", role: "fun", px: Theme.tBody },
                                { k: "E", cap: "EXP", role: "fun", px: Theme.tLabel },
                                { k: " mod ", cap: "mod", role: "fun", px: Theme.tBody },
                                { k: "ans", cap: "Ans", role: "fun", px: Theme.tBody }
                            ];
                        }
                        onPressed: function (k) { win.sciKey(k); }
                    }

                    KeyGrid {
                        id: quickGrid
                        visible: !keysArea.sci
                        width: parent.width
                        height: Theme.px(Math.round((parent.height - 5 * win.keyGap) / 6))
                        columns: 4
                        lit: win.flashKey
                        model: [
                            { k: "(", cap: "(", role: "fun", px: Theme.typePx(18) },
                            { k: ")", cap: ")", role: "fun", px: Theme.typePx(18) },
                            { k: "\u00B2", cap: "x\u00B2", role: "fun", px: Theme.typePx(16) },
                            { k: "\u221A(", cap: "\u221A", role: "fun", px: Theme.typePx(18) }
                        ]
                        onPressed: function (k) { win.press(k); }
                    }

                    KeyGrid {
                        id: mainGrid
                        y: keysArea.sci ? keysArea.sciH + Theme.s4 : quickGrid.height + win.keyGap
                        width: parent.width
                        height: parent.height - y
                        columns: 4
                        lit: win.flashKey
                        model: [
                            { k: "C", cap: "C", role: "op" }, { k: "\u232B", cap: "\u232B", role: "op" },
                            { k: "%", cap: "%", role: "aux" }, { k: "\u00F7", cap: "\u00F7", role: "op" },
                            { k: "7" }, { k: "8" }, { k: "9" }, { k: "\u00D7", cap: "\u00D7", role: "op" },
                            { k: "4" }, { k: "5" }, { k: "6" }, { k: "\u2212", cap: "\u2212", role: "op" },
                            { k: "1" }, { k: "2" }, { k: "3" }, { k: "+", cap: "+", role: "op" },
                            { k: "\u00B1", cap: "\u00B1", role: "aux" }, { k: "0" }, { k: "." }, { k: "=", cap: "=", role: "equals" }
                        ]
                        onPressed: function (k) { win.press(k); }
                    }
                }

                // history / memory panel
                Item {
                    id: panel
                    anchors.fill: parent
                    visible: win.mode !== "convert" && win.panelOpen

                    RowLayout {
                        id: panelHead
                        width: parent.width
                        height: Theme.instBtnH
                        spacing: Theme.s4
                        AppSeg {
                            options: [
                                { value: "history", label: qsTr("History") },
                                { value: "memory", label: qsTr("Memory") }
                            ]
                            value: win.panelTab
                            onSelected: function (v) { win.panelTab = v; }
                        }
                        Item { Layout.fillWidth: true }
                        AppGhost {
                            mark: win.panelTab === "history" ? qsTr("Clear history") : qsTr("Clear memory")
                            enabled: win.panelTab === "history" ? win.tape.length > 0 : win.memList.length > 0
                            onTapped: { if (win.panelTab === "history") win.clearTape(); else win.mem("MC"); }
                        }
                    }

                    StatStrip {
                        id: panelStrip
                        anchors.top: panelHead.bottom
                        anchors.topMargin: Theme.s4
                        width: parent.width
                        model: win.panelStats
                    }

                    Item {
                        id: panelBody
                        anchors.top: panelStrip.bottom
                        anchors.topMargin: Theme.s4
                        anchors.bottom: parent.bottom
                        width: parent.width

                    ListView {
                        id: tapeList
                        anchors.fill: parent
                        visible: win.panelTab === "history"
                        clip: true
                        spacing: Theme.s3
                        model: win.tape
                        boundsBehavior: Flickable.StopAtBounds
                        delegate: Item {
                            id: trow
                            required property var modelData
                            required property int index
                            width: tapeList.width
                            height: 56
                            readonly property string answerRaw: trow.modelData.raw || String(trow.modelData.result).replace(/,/g, "")

                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.soften(Theme.text, Theme.aFaint)
                                border.width: win.faceBorder
                                border.color: Theme.soften(Theme.text, Theme.aWash)
                                HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: trowHov.hovered; pressed: trowTap.pressed }
                            }
                            Text {
                                x: Theme.s5
                                y: Theme.s4
                                width: parent.width - 2 * Theme.s5 - editBtn.width - Theme.s4
                                height: Theme.lhLabel
                                text: Eng.pretty(trow.modelData.expr, win.group) + " ="
                                color: Theme.textMuted
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tLabel
                                elide: Text.ElideLeft
                                maximumLineCount: 1
                                verticalAlignment: Text.AlignVCenter
                                renderType: Theme.textCrisp
                            }
                            Text {
                                x: Theme.s5
                                y: parent.height - height - Theme.s4
                                width: parent.width - 2 * Theme.s5 - editBtn.width - Theme.s4
                                height: Theme.lhTitle - Theme.s2
                                text: trow.modelData.result
                                color: Theme.text
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tTitle
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                verticalAlignment: Text.AlignVCenter
                                renderType: Theme.textCrisp
                            }
                            HoverHandler { id: trowHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: trowTap; onTapped: { win.reuse(trow.answerRaw); padFocus.forceActiveFocus(); } }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: Menu.openAtPointer([
                                    { label: qsTr("Use the answer"), action: function () { win.reuse(trow.answerRaw); } },
                                    { label: qsTr("Edit the sum"), action: function () { win.editSum(trow.modelData.expr); } },
                                    { label: qsTr("Copy the answer"), action: function () { win.copyText(trow.answerRaw); } },
                                    { label: qsTr("Copy the sum"), action: function () { win.copyText(trow.modelData.expr); } },
                                    { label: qsTr("Remove this line"), action: function () { win.dropTape(trow.index); } }
                                ], null, qsTr("History"), 0, 0)
                            }
                            AppGhost {
                                id: editBtn
                                compact: true
                                mark: qsTr("Edit")
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                onTapped: { win.editSum(trow.modelData.expr); padFocus.forceActiveFocus(); }
                            }
                        }

                    }
                    Column {
                            parent: panelBody
                            anchors.centerIn: panelBody
                            visible: win.panelTab === "history" && win.tape.length === 0
                            spacing: Theme.s3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTr("No calculations yet")
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Font.Medium
                                renderType: Theme.textCrisp
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTr("Every answer lands here. Tap one to use it again.")
                                color: Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption + 1
                                renderType: Theme.textCrisp
                            }
                        }

                    ListView {
                        id: memList
                        anchors.fill: parent
                        visible: win.panelTab === "memory"
                        clip: true
                        spacing: Theme.s3
                        model: win.memList
                        boundsBehavior: Flickable.StopAtBounds
                        delegate: Item {
                            id: mrow
                            required property var modelData
                            required property int index
                            width: memList.width
                            height: 56
                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.soften(Theme.text, Theme.aFaint)
                                border.width: win.faceBorder
                                border.color: Theme.soften(Theme.text, Theme.aWash)
                                HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: mrowHov.hovered; pressed: mrowTap.pressed }
                            }
                            Text {
                                x: Theme.s5
                                y: Theme.s4
                                text: mrow.index === 0 ? "M1  " + qsTr("TOP") : "M" + (mrow.index + 1)
                                color: Theme.textMuted
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tLabel
                                font.letterSpacing: Theme.trackLabel
                                height: Theme.lhLabel
                                renderType: Theme.textCrisp
                            }
                            Text {
                                x: Theme.s5
                                y: parent.height - height - Theme.s4
                                width: parent.width - 2 * Theme.s5 - memBtns.width - Theme.s4
                                height: Theme.lhTitle - Theme.s2
                                text: win.fmt(mrow.modelData)
                                color: Theme.text
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tTitle
                                font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                verticalAlignment: Text.AlignVCenter
                                renderType: Theme.textCrisp
                            }
                            HoverHandler { id: mrowHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: mrowTap; onTapped: { win.recallValue(mrow.modelData); win.panelOpen = false; padFocus.forceActiveFocus(); } }
                            Row {
                                id: memBtns
                                spacing: Theme.s2
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                AppGhost { compact: true; mark: "M+"; onTapped: win.memSlot(mrow.index, "M+") }
                                AppGhost { compact: true; mark: "M\u2212"; onTapped: win.memSlot(mrow.index, "M\u2212") }
                                AppGhost { compact: true; mark: "MC"; onTapped: win.memSlot(mrow.index, "MC") }
                            }
                        }
                    }

                    Column {
                            parent: panelBody
                            anchors.centerIn: panelBody
                            visible: win.panelTab === "memory" && win.memList.length === 0
                            spacing: Theme.s3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTr("Memory is empty")
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Font.Medium
                                renderType: Theme.textCrisp
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTr("MS keeps the number on screen. M+ and M\u2212 add to the top one.")
                                color: Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption + 1
                                renderType: Theme.textCrisp
                            }
                        }
                    }
                }

                // converter
                Item {
                    id: conv
                    anchors.fill: parent
                    visible: win.mode === "convert"

                    readonly property int catH: Theme.instBtnH
                    readonly property int catBlockH: 3 * catH + 2 * win.keyGap
                    readonly property int cardH: 72
                    readonly property bool needsFeed: win.cvCat.needsFeed === true

                    KeyGrid {
                        id: catGrid
                        width: parent.width
                        height: conv.catBlockH
                        columns: 4
                        model: {
                            var out = [], c = win.cvCats;
                            for (var i = 0; i < c.length; i++)
                                out.push({ k: c[i].id, cap: c[i].name, role: "chip", on: c[i].id === win.cvCatId });
                            return out;
                        }
                        onPressed: function (k) { win.cvSelectCat(k); }
                    }

                    // FROM and TO
                    Item {
                        id: cards
                        y: catGrid.height + Theme.s4
                        width: parent.width
                        height: 2 * conv.cardH + win.keyGap
                        visible: !conv.needsFeed

                        Repeater {
                            model: [ "from", "to" ]
                            delegate: Item {
                                id: card
                                required property string modelData
                                readonly property bool isFrom: card.modelData === "from"
                                readonly property bool picked: win.cvPick === card.modelData
                                y: card.isFrom ? 0 : conv.cardH + win.keyGap
                                width: cards.width
                                height: conv.cardH

                                SmoothRect {
                                    anchors.fill: parent
                                    radius: Theme.r2
                                    color: card.picked ? Theme.soften(Theme.accent, Theme.aHover) : Theme.soften(Theme.text, Theme.aFaint)
                                    border.width: win.faceBorder
                                    border.color: card.picked ? Theme.soften(Theme.lookSeam, Theme.aFocus) : Theme.soften(Theme.text, Theme.aWash)
                                    HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: cardHov.hovered; pressed: cardTap.pressed }
                                }
                                Rectangle {
                                    visible: card.picked
                                    x: 0
                                    y: Theme.r2
                                    width: 4
                                    height: parent.height - 2 * Theme.r2
                                    radius: 2
                                    color: Theme.accent
                                }
                                AppCap {
                                    x: Theme.s6
                                    y: Theme.s4
                                    label: card.isFrom ? qsTr("From") : qsTr("To")
                                    width: 60
                                }
                                Text {
                                    id: unitLabel
                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.s5
                                    y: Theme.s4
                                    height: Theme.lhLabel
                                    text: Units.unit(win.cvCat, card.isFrom ? win.cvFrom : win.cvTo)
                                          ? Units.unit(win.cvCat, card.isFrom ? win.cvFrom : win.cvTo).name : ""
                                    color: Theme.textMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    elide: Text.ElideLeft
                                    width: parent.width - 2 * Theme.s5 - 80
                                    horizontalAlignment: Text.AlignRight
                                    verticalAlignment: Text.AlignVCenter
                                    renderType: Theme.textCrisp
                                }
                                Row {
                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.s5
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: Theme.s4
                                    spacing: Theme.s3
                                    height: 32
                                    Text {
                                        id: cardNum
                                        width: Math.min(implicitWidth, card.width - 2 * Theme.s5 - cardSym.width - Theme.s3 - Theme.s4)
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: card.isFrom ? win.cvPrettyInput()
                                              : (win.cvResult === null ? "\u2014" : win.fmt(win.cvResult))
                                        color: Theme.text
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.typePx(26)
                                        font.weight: Font.Medium
                                        font.features: ({ "tnum": 1 })
                                        fontSizeMode: Text.HorizontalFit
                                        minimumPixelSize: Theme.tBody
                                        horizontalAlignment: Text.AlignRight
                                        renderType: Theme.textCrisp
                                    }
                                    Text {
                                        id: cardSym
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: win.unitName(card.isFrom ? win.cvFrom : win.cvTo)
                                        color: Theme.accent
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tBody
                                        font.weight: Font.DemiBold
                                        renderType: Theme.textCrisp
                                    }
                                }
                                HoverHandler { id: cardHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: cardTap; onTapped: { win.cvPick = card.modelData; padFocus.forceActiveFocus(); } }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: Menu.openAtPointer([
                                        { label: qsTr("Copy the answer"), action: function () { win.copyResult(); } },
                                        { label: qsTr("Swap the units"), action: function () { win.cvSwap(); } },
                                        { label: qsTr("Paste a number"), action: function () { win.pasteNumber(); } }
                                    ], null, qsTr("Convert"), 0, 0)
                                }
                            }
                        }

                        // the swap control sits on the seam between the two cards
                        CalcKey {
                            width: 40
                            height: 24
                            x: Math.round((cards.width - width) / 2)
                            y: conv.cardH + Math.floor(win.keyGap / 2) - Math.round(height / 2)
                            role: "chip"
                            caption: "\u21C5"
                            onTapped: win.cvSwap()
                        }
                    }

                    // every unit of the category at once
                    ListView {
                        id: unitList
                        // whole rows only, centred in the space between the cards and the keypad
                        readonly property int rowH: 28
                        readonly property int keypadH: 4 * 38 + 3 * win.keyGap
                        readonly property int freeH: Math.max(0, conv.height - (cards.y + cards.height) - keypadH - 2 * Theme.s4)
                        readonly property int rows: Math.max(1, Math.floor(unitList.freeH / unitList.rowH))
                        y: cards.y + cards.height + Theme.s4 + Math.max(0, Math.floor((unitList.freeH - unitList.rows * unitList.rowH) / 2))
                        width: parent.width
                        height: unitList.rows * unitList.rowH
                        snapMode: ListView.SnapToItem
                        visible: !conv.needsFeed
                        clip: true
                        // the units themselves, not their values: typing a digit must not rebuild the list and send it back to the top
                        model: win.cvUnits
                        boundsBehavior: Flickable.StopAtBounds
                        function reveal() {
                            var id = win.cvPick === "from" ? win.cvFrom : win.cvTo;
                            for (var i = 0; i < win.cvUnits.length; i++)
                                if (win.cvUnits[i].id === id) {
                                    var first = Math.max(0, Math.min(win.cvUnits.length - unitList.rows, i - Math.floor((unitList.rows - 1) / 2)));
                                    unitList.positionViewAtIndex(first, ListView.Beginning);
                                    return;
                                }
                        }
                        Connections {
                            target: win
                            function onCvPickChanged() { Qt.callLater(unitList.reveal); }
                            function onCvCatIdChanged() { Qt.callLater(unitList.reveal); }
                            function onModeChanged() { Qt.callLater(unitList.reveal); }
                        }
                        onVisibleChanged: if (unitList.visible) Qt.callLater(unitList.reveal)
                        onHeightChanged: if (unitList.visible) Qt.callLater(unitList.reveal)
                        Component.onCompleted: Qt.callLater(unitList.reveal)
                        delegate: Item {
                            id: urow
                            required property var modelData
                            readonly property bool isFrom: urow.modelData.id === win.cvFrom
                            readonly property bool isTo: urow.modelData.id === win.cvTo
                            readonly property var amount: Units.convert(win.cvCat, win.cvFrom, urow.modelData.id, win.cvValue)
                            width: unitList.width
                            height: unitList.rowH
                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r1
                                color: urow.isFrom || urow.isTo ? Theme.soften(Theme.accent, 0.14) : "transparent"
                                HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: urowHov.hovered; pressed: urowTap.pressed }
                            }
                            Rectangle {
                                visible: urow.isFrom || urow.isTo
                                x: 0
                                y: 6
                                width: 3
                                height: parent.height - 12
                                radius: 1.5
                                color: Theme.accent
                            }
                            Text {
                                x: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width * 0.5
                                text: urow.modelData.name
                                color: urow.isFrom || urow.isTo ? Theme.text : Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                font.weight: urow.isFrom || urow.isTo ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width * 0.5 - Theme.s5
                                text: (urow.amount === null ? "\u2014" : win.fmt(urow.amount)) + "  " + urow.modelData.sym
                                color: Theme.text
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tLabel
                                font.features: ({ "tnum": 1 })
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideLeft
                                renderType: Theme.textCrisp
                            }
                            HoverHandler { id: urowHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: urowTap; onTapped: { win.cvSetUnit(win.cvPick, urow.modelData.id); padFocus.forceActiveFocus(); } }
                        }
                    }

                    // converter keypad
                    KeyGrid {
                        id: cvPad
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: unitList.keypadH
                        visible: !conv.needsFeed
                        columns: 4
                        lit: win.flashKey
                        model: [
                            { k: "7", px: Theme.typePx(20) }, { k: "8", px: Theme.typePx(20) }, { k: "9", px: Theme.typePx(20) }, { k: "\u232B", cap: "\u232B", role: "op", px: Theme.typePx(20) },
                            { k: "4", px: Theme.typePx(20) }, { k: "5", px: Theme.typePx(20) }, { k: "6", px: Theme.typePx(20) }, { k: "C", cap: "C", role: "op", px: Theme.typePx(20) },
                            { k: "1", px: Theme.typePx(20) }, { k: "2", px: Theme.typePx(20) }, { k: "3", px: Theme.typePx(20) }, { k: "\u00B1", cap: "\u00B1", role: "aux", px: Theme.typePx(20) },
                            { k: "0", span: 2, px: Theme.typePx(20) }, { k: ".", px: Theme.typePx(20) }, { k: "swap", cap: "\u21C5", role: "aux", px: Theme.typePx(20) }
                        ]
                        onPressed: function (k) { if (k === "swap") win.cvSwap(); else win.press(k); }
                    }

                    // CURRENCY, no feed: say so plainly, and show what a feed will fill in
                    Column {
                        id: noFeed
                        visible: conv.needsFeed
                        y: catGrid.height + Theme.s4
                        width: parent.width
                        height: parent.height - y
                        spacing: Theme.s4

                        AppCap { label: qsTr("Exchange rates") }
                        StatStrip {
                            width: parent.width
                            model: [
                                { label: qsTr("Source"), value: qsTr("None"), level: -1 },
                                { label: qsTr("Updated"), value: qsTr("Never"), level: -1 },
                                { label: qsTr("Rates"), value: "0", level: -1 }
                            ]
                        }
                        Item {
                            width: parent.width
                            height: noFeedBody.implicitHeight + 2 * Theme.s5
                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.soften(Theme.text, Theme.aFaint)
                                border.width: win.faceBorder
                                border.color: Theme.soften(Theme.text, Theme.aWash)
                            }
                            Column {
                                id: noFeedBody
                                x: Theme.s6
                                y: Theme.s5
                                width: parent.width - 2 * Theme.s6
                                spacing: Theme.s4
                                Text {
                                    width: parent.width
                                    text: qsTr("There is no exchange-rate source on this system")
                                    wrapMode: Text.WordWrap
                                    color: Theme.text
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: Font.DemiBold
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    wrapMode: Text.WordWrap
                                    text: qsTr("Currency needs live rates. Nothing here is guessed or built in, so there is nothing to convert yet. Every other tab works without one.")
                                    color: Theme.textMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    lineHeight: 1.3
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    wrapMode: Text.WrapAnywhere
                                    text: "{ \"base\": \"EUR\", \"asOf\": \"2026-11-27\", \"rates\": { \"USD\": 1.08, \u2026 } }"
                                    color: Theme.textDim
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    wrapMode: Text.WrapAnywhere
                                    text: qsTr("When a rates file appears at ~/.cache/nyxus/rates.json this tab fills in by itself.")
                                    color: Theme.textMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    lineHeight: 1.3
                                    renderType: Theme.textCrisp
                                }
                            }
                        }
                        AppGhost {
                            anchors.horizontalCenter: parent.horizontalCenter
                            icon: "refresh"
                            mark: qsTr("Check again")
                            onTapped: ratesFile.reload()
                        }
                    }
                }
            }
        }
    }
}
