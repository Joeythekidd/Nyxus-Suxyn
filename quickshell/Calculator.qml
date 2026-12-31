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
// TYPE: ONE ladder, one face (T-0253): Inter, with tabular figures for the numbers and the keys.
//
// CURRENCY has no rates in this system and none are invented here. The Currency tab shows an empty state until a
// feed file appears at $XDG_CACHE_HOME/nyxus/rates.json (~/.cache when unset — the place calc-rates.py writes;
// see CalcUnits.js for the shape); nothing in this file touches the network.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "CalcEngine.js" as Eng
import "CalcUnits.js" as Units
import "CalcProg.js" as Pg

AppWindow {
    id: win

    titleText: qsTr("Calculator")
    iconName: "nyxus-calculator"
    subtitleText: win.mode === "graph" ? qsTr("RAD") : win.mode === "convert" ? (win.cvCat.asOf ? win.cvCat.name + " \u00B7 " + win.ratesDate() : win.cvCat.name)
                : win.mode === "scientific" ? (win.degrees ? qsTr("DEG") : qsTr("RAD"))
                : win.mode === "programmer" ? Pg.baseName(win.pgBase) + " \u00B7 " + Pg.wordName(win.pgWord) : ""
    open: Bus.calculatorOpen
    onDismissed: Bus.calculatorOpen = false
    // AppSlot: a sum that is still being typed is not in the state file, so the window is kept while there is one
    readonly property bool unsavedWork: (win.expr !== "" && !win.awaiting) || win.pgToks.length > 0 || win.pgHasCur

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
    property string mode: "standard"          // standard | scientific | programmer | convert
    property bool panelOpen: false            // the history / memory panel replaces the keys
    property string panelTab: "history"       // history | memory
    property bool tapeOpen: false             // the tape ribbon under the display: folded to the last sum, or the last three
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

    // ── programmer state ────────────────────────────────────────────────────
    // A value is a 64-bit two's-complement pattern { h, l } (CalcProg.js); every number is wrapped to pgWord bits.
    readonly property bool prog: win.mode === "programmer"
    property int pgBase: 16                   // the INPUT base: 16 | 10 | 8 | 2
    property int pgWord: 64                   // 64 QWORD | 32 DWORD | 16 WORD | 8 BYTE
    property var pgToks: []                   // the sum so far: { t:"n", v } | { t:"o", o } | { t:"(" } | { t:")" }
    property string pgCur: ""                 // the number being typed, in pgBase (decimal may carry a "-")
    property bool pgHasCur: false
    property bool pgReplace: false            // NOT / +- / a bit flip made pgCur: the next digit starts a new number
    property bool pgAwait: false              // "=" was just pressed: pgVal is the answer
    property var pgVal: ({ h: 0, l: 0 })      // the last operand or answer shown when nothing is being typed
    property var pgRepeat: null               // { o, rhs } so that "=" again repeats the last step
    property string pgShift: "arith"          // what << and >> do: arith | logic | rot | rotc
    property bool pgCarry: false              // the carry flag the rotate-through-carry shifts use
    property bool pgBits: false               // the bit-toggling keypad replaces the number pad

    // ── converter state ─────────────────────────────────────────────────────
    property var ratesFeed: null              // $XDG_CACHE_HOME/nyxus/rates.json, written by calc-rates.py (the ECB daily rates)
    property bool ratesFailed: false          // the cached rates file exists but could not be read or parsed
    property string ratesState: ""            // "" | "fetching" | an error sentence (offline: the cached copy is used)
    // "2 Dec" / "Rates from 2 Dec"
    function ratesDate() {
        var a = win.ratesFeed && win.ratesFeed.asOf ? String(win.ratesFeed.asOf) : "";
        var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(a);
        if (!m) return a;
        return new Date(parseInt(m[1], 10), parseInt(m[2], 10) - 1, parseInt(m[3], 10)).toLocaleDateString(Qt.locale(), "d MMM");
    }
    function ratesFrom() { var d = win.ratesDate(); return d.length ? qsTr("Rates from %1").arg(d) : qsTr("Rates"); }
    // ask for today's rates: quietly when the copy is under 12 hours old, always when asked by hand
    function fetchRates(force) {
        if (ratesProc.running) return;
        win.ratesState = "fetching";
        ratesTimeout.restart();
        ratesProc.command = ["python3", Quickshell.shellPath("calc-rates.py"), "fetch"].concat(force ? [] : ["--if-older", "43200"]);
        ratesProc.running = true;
    }
    Process {
        id: ratesProc
        stdout: StdioCollector {
            onStreamFinished: {
                ratesTimeout.stop();
                var j = null;
                try { j = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { }
                win.ratesState = (j && j.ok) ? "" : ((j && j.error) || qsTr("Could not get the rates."));
                ratesFile.reload();
            }
        }
        // a helper that dies without a last line still resolves "Updating rates…"
        onExited: function (code) {
            if (code !== 0 && win.ratesState === "fetching") { win.ratesState = qsTr("Could not get the rates."); ratesFile.reload(); }
        }
    }
    // a helper that cannot start reports no exit at all (see Run.qml): resolve by time instead of waiting for ever
    Timer {
        id: ratesTimeout
        interval: 30000
        onTriggered: {
            if (ratesProc.running) ratesProc.running = false;
            if (win.ratesState === "fetching") { win.ratesState = qsTr("The rates helper did not answer."); ratesFile.reload(); }
        }
    }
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
                                    : win.prog ? win.pgBig
                                    : win.awaiting ? Eng.format(win.lastValue, { group: win.group, precision: win.precision })
                                    : win.expr === "" ? "0"
                                    : win.previewText !== "" ? win.previewText : "0"
    readonly property string exprText: win.prog ? win.pgExprText : win.awaiting ? Eng.pretty(win.doneExpr, win.group) + " ="
                                                    : Eng.pretty(win.expr, win.group)
    // the number the memory keys act on: the answer on screen, else the live preview, else 0
    readonly property real shownValue: {
        if (win.prog) return Number(Pg.signedDec(win.pgShown, win.pgWord));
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
    // the answer is the centre-piece: its figure grows with the window (38 in the small one, up to 60), and the
    // display grows with the figure
    // A SHORT window keeps its keys: the figure follows the window's height as well as its width (38 again at the
    // smallest, as in 1.0), and the unfolded tape shows as many of its three lines as leave the digit keys their height
    // (at 860 x 560 three lines pressed the six rows of keys to 26 px and cut the lowest row).
    readonly property int heroPx: Math.max(38, Math.min(60, Math.round((win.width - 2 * Theme.s8) / 11), Math.round((win.height - 400) / 5)))
    readonly property int tapeMax: win.height >= 680 ? 3 : (win.height >= 620 ? 2 : 1)
    readonly property bool shortWin: win.height < 620
    readonly property int displayH: (win.height >= 700 ? 120 : 104) + (win.heroPx - 38)
    readonly property int memH: 28

    // ── small helpers ───────────────────────────────────────────────────────
    function toggleAngle() { SettingsStore.setValue("app_calc_angle", win.degrees ? "Radians" : "Degrees"); }
    function toggleGroup() { SettingsStore.setValue("app_calc_thousands", !win.group); }
    function fmt(v) { return Eng.format(v, { group: win.group, precision: win.precision }); }
    // a word is read at a glance, a sentence is not: it stays longer
    function note(s) { win.notice = s; noticeTimer.interval = Math.max(1400, 65 * s.length); noticeTimer.restart(); }
    function flash(k) { win.flashKey = k; flashTimer.restart(); }

    function setMode(m) {
        win.startApplied = true;
        if (m === win.mode) return;
        win.mode = m;
        win.notice = "";                    // it was about the page before
        if (m === "convert" || m === "date" || m === "graph") win.panelOpen = false;
        win.markDirty();
        if (m === "graph") graphMode.focusPlot(); else padFocus.forceActiveFocus();
    }
    function togglePanel(tab) {
        if (win.mode === "convert" || win.mode === "date" || win.mode === "graph") return;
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
        if (win.mode === "date" || win.mode === "graph") return;
        if (win.mode === "convert") { win.cvPress(k); return; }
        if (win.prog) { win.pgPress(k); return; }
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
                                mem: win.memList, tape: win.tape.length, mode: win.mode, pg: win.prog ? win.pgDump() : null,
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
        win.pgClear(); win.pgBase = 16; win.pgWord = 64; win.pgShift = "arith"; win.pgCarry = false; win.pgBits = false;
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
        win.markMine();
        if (win.copyOnEquals) Run.copy(win.fmt(value), null, function (why) { win.note(qsTr("Couldn't copy the result — %1").arg(why)); });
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
        win.markMine();
        win.flash(op);
    }
    function recallValue(v) {
        var raw = Eng.raw(v);
        if (win.mode === "convert") { win.cvText = raw.replace("E-", "e-").replace("E", "e"); return; }
        if (win.prog) { win.pgLoadNumber(v); return; }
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
        win.markMine();
    }

    // ── history ─────────────────────────────────────────────────────────────
    function reuse(raw) {
        if (!raw || !String(raw).length) return;
        if (win.mode === "convert") { win.cvText = String(raw); return; }
        if (win.prog) { win.pgLoadNumber(Number(String(raw).replace("E", "e"))); win.panelOpen = false; return; }
        if (win.awaiting) win.startNew(String(raw));
        else win.expr += (win.endsOperand() ? "\u00D7" : "") + String(raw);
        win.panelOpen = false;
    }
    function editSum(e) {
        if (win.prog) win.mode = "standard";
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
        Run.copy(t, function () { win.note(qsTr("Copied")); },
                 function (why) { win.note(qsTr("Couldn't copy — %1").arg(why)); });
    }
    // Ctrl+W / Ctrl+Q: close. Lives HERE, not in the IpcHandler, so key handlers can call it (check-all.sh found Ctrl+W dead).
    function dismiss() { Bus.calculatorOpen = false; }
    function copyResult() {
        if (win.mode === "convert") {
            if (win.cvResult !== null) win.copyText(Eng.raw(win.cvResult));
            return;
        }
        if (win.prog) { win.pgCopy(win.pgBase, false); return; }
        var t = win.awaiting ? win.lastRaw : (win.shownValue !== 0 || win.expr !== "" ? Eng.raw(win.shownValue) : "0");
        win.copyText(t);
    }
    function pasteNumber() {
        win.notice = "";                    // what an earlier paste was told is not said of this one
        pasteProc.failed = false;
        pasteProc.running = false;
        pasteProc.running = true;
    }
    function acceptPaste(raw) {
        var t = String(raw).trim().replace(/(\d),(?=\d{3}(?!\d))/g, "$1");
        if (t.length === 0) { win.note(qsTr("There are no numbers on the clipboard.")); return; }
        if (t.length > 200) { win.note(qsTr("The clipboard text is too long to paste.")); return; }
        if (win.prog) { win.pgPaste(String(raw)); return; }
        if (win.mode === "convert") {
            if (/^-?\d*\.?\d+$/.test(t.replace(/\u2212/g, "-"))) { win.cvText = t.replace(/\u2212/g, "-"); }
            else win.note(qsTr("The clipboard does not hold a number."));
            return;
        }
        if (!Eng.evaluate(t, win.opts).ok && !Eng.preview(t, win.opts)) { win.note(qsTr("The clipboard does not hold a number or a sum.")); return; }
        if (win.awaiting) win.startNew(t);
        else win.expr += t;
    }

    // ═════════════ programmer mode ═════════════
    // Words: HEX/DEC/OCT/BIN show the same pattern four ways; DEC reads it SIGNED, the others as the bare bits. The
    // word size is a hard wall: every number, operand and answer is wrapped to it (127 + 1 in a BYTE is -128).
    readonly property var pgShown: win.pgHasCur ? Pg.parse(win.pgCur, win.pgBase, win.pgWord).v : win.pgVal
    function pgText(v, b) { return Pg.toStr(v, b, win.pgWord, b === 10); }
    function pgPlain(v, b) { return win.pgText(v, b); }
    function pgPretty(v, b) { return Pg.pretty(win.pgText(v, b), b, win.group); }
    readonly property string pgBig: win.pgHasCur ? Pg.pretty(win.pgCur, win.pgBase, win.group) : win.pgPretty(win.pgVal, win.pgBase)
    readonly property string pgExprText: win.pgToks.length === 0 ? ""
        : Pg.render(win.pgToks, win.pgBase, win.pgWord, win.group) + (win.pgAwait ? " =" : "")
    // the four rows under the display; BIN is padded to the whole word and grouped in nibbles, as Windows shows it
    readonly property var pgRows: {
        var v = win.pgShown, out = [], bs = [16, 10, 8, 2];
        for (var i = 0; i < 4; i++) {
            var b = bs[i], t = win.pgText(v, b), shown;
            if (b === 2) {
                while (t.length < win.pgWord) t = "0" + t;
                shown = Pg.pretty(t, 2, true);
                if (win.pgWord === 64) { var parts = shown.split(" "); shown = parts.slice(0, 8).join(" ") + "\n" + parts.slice(8).join(" "); }
            } else shown = Pg.pretty(t, b, win.group);
            out.push({ b: b, name: Pg.baseName(b), plain: t, text: shown });
        }
        return out;
    }
    function pgDump() {
        var rows = {};
        for (var i = 0; i < win.pgRows.length; i++) rows[win.pgRows[i].name] = win.pgRows[i].plain;
        return { base: Pg.baseName(win.pgBase), word: win.pgWord, cur: win.pgHasCur ? win.pgCur : null, expr: win.pgExprText,
                 big: win.pgBig, rows: rows, awaiting: win.pgAwait, shift: win.pgShift, carry: win.pgCarry, bits: win.pgBits };
    }
    function pgFresh() {
        win.pgToks = []; win.pgAwait = false; win.pgHasCur = false; win.pgCur = ""; win.pgRepeat = null; win.pgReplace = false;
    }
    function pgClear() { win.pgFresh(); win.pgVal = Pg.ZERO; win.recallIdx = -1; }
    function pressClear() { if (win.prog) { win.errText = ""; win.flash("clr"); win.pgClear(); } else win.press("C"); }
    function pgSetCur(v) { win.pgCur = win.pgText(v, win.pgBase); win.pgHasCur = true; }
    function pgPush(tok) { var t = win.pgToks.slice(); t.push(tok); win.pgToks = t; }
    function pgLast() { return win.pgToks.length ? win.pgToks[win.pgToks.length - 1] : null; }
    function pgCommit() {
        if (!win.pgHasCur) return false;
        var r = Pg.parse(win.pgCur, win.pgBase, win.pgWord);
        win.pgPush({ t: "n", v: r.v });
        win.pgVal = r.v; win.pgHasCur = false; win.pgCur = ""; win.pgReplace = false;
        return true;
    }
    function pgOpen() {
        var n = 0, t = win.pgToks;
        for (var i = 0; i < t.length; i++) { if (t[i].t === "(") n++; else if (t[i].t === ")") n--; }
        return n;
    }

    function pgDigit(k) {
        var d = Pg.digitVal(k);
        if (d < 0 || d >= win.pgBase) return;
        if (win.pgAwait) win.pgFresh();
        else if (win.pgReplace) { win.pgHasCur = false; win.pgCur = ""; }
        win.pgReplace = false;
        var last = win.pgLast();
        if (last && (last.t === "n" || last.t === ")")) return;
        var cur = win.pgHasCur ? win.pgCur : "";
        if (cur === "0" || cur === "-0") cur = cur.slice(0, -1);
        var nx = cur + k.toUpperCase();
        var r = Pg.parse(nx, win.pgBase, win.pgWord);
        if (!r.ok) return;
        // decimal is read signed: a bare positive number may not spill into the sign bit (200 does not fit a BYTE; -128 does)
        if (win.pgBase === 10 && nx.charAt(0) !== "-" && Pg.isNeg(r.v, win.pgWord)) return;
        win.pgCur = nx; win.pgHasCur = true;
    }
    function pgOp(o) {
        win.pgReplace = false;
        if (win.pgAwait) { win.pgToks = [{ t: "n", v: win.pgVal }]; win.pgAwait = false; win.pgRepeat = null; }
        else if (win.pgHasCur) win.pgCommit();
        else {
            var last = win.pgLast();
            if (last === null) win.pgPush({ t: "n", v: win.pgVal });
            else if (last.t === "o") { var t = win.pgToks.slice(); t[t.length - 1] = { t: "o", o: o }; win.pgToks = t; return; }
            else if (last.t === "(") win.pgPush({ t: "n", v: Pg.ZERO });
        }
        win.pgPush({ t: "o", o: o });
    }
    // NOT and +/- act on the number on screen at once and leave it to be typed over or used
    function pgUnary(fn) {
        var v;
        if (win.pgAwait) { v = win.pgVal; win.pgFresh(); }
        else v = win.pgShown;
        var last = win.pgLast();
        if (last && (last.t === "n" || last.t === ")")) return;
        win.pgSetCur(fn(v));
        win.pgReplace = true;
    }
    function pgParen(c) {
        win.pgReplace = false;
        var last = win.pgLast();
        if (c === "(") {
            if (win.pgAwait) win.pgFresh();
            if (win.pgHasCur) return;
            last = win.pgLast();
            if (last && (last.t === "n" || last.t === ")")) return;
            win.pgPush({ t: "(" });
        } else {
            if (win.pgAwait || win.pgOpen() <= 0) return;
            win.pgCommit();
            last = win.pgLast();
            if (!last || last.t === "o" || last.t === "(") return;
            win.pgPush({ t: ")" });
        }
    }
    function pgBackspace() {
        win.pgReplace = false;
        if (win.pgAwait) {
            win.pgCur = win.pgText(win.pgVal, win.pgBase); win.pgHasCur = true;
            win.pgToks = []; win.pgAwait = false; win.pgRepeat = null;
        }
        if (!win.pgHasCur) return;
        var c = win.pgCur.slice(0, -1);
        win.pgCur = (c === "" || c === "-") ? "0" : c;
    }
    function pgEquals() {
        win.pgReplace = false;
        if (win.pgAwait) {
            if (win.pgRepeat === null) return;
            win.pgFinish([{ t: "n", v: win.pgVal }, { t: "o", o: win.pgRepeat.o }, { t: "n", v: win.pgRepeat.rhs }]);
            return;
        }
        win.pgCommit();
        var t = win.pgToks.slice();
        if (t.length === 0) return;
        var last = t[t.length - 1];
        if (last.t === "o") t.push({ t: "n", v: win.pgVal });
        else if (last.t === "(") t.push({ t: "n", v: Pg.ZERO });
        var open = 0;
        for (var i = 0; i < t.length; i++) { if (t[i].t === "(") open++; else if (t[i].t === ")") open--; }
        while (open-- > 0) t.push({ t: ")" });
        if (t.length === 1 && t[0].t === "n") { win.pgToks = []; win.pgVal = t[0].v; return; }
        win.pgFinish(t);
    }
    function pgFinish(t) {
        var res = Pg.evaluate(t, win.pgWord, win.pgCarry);
        if (!res.ok) { win.errText = res.error; win.pgFresh(); return; }
        win.pgRecord(t, res.v);
        win.pgToks = t; win.pgVal = res.v; win.pgCarry = res.carry; win.pgAwait = true;
        win.pgHasCur = false; win.pgCur = "";
        win.pgRepeat = (t.length === 3 && t[1].t === "o") ? { o: t[1].o, rhs: t[2].v } : null;
    }
    function pgRecord(t, v) {
        var next = win.tape.slice();
        next.unshift({ expr: Pg.render(t, win.pgBase, win.pgWord, false), result: win.pgPretty(v, win.pgBase),
                       raw: Pg.signedDec(v, win.pgWord), at: Date.now(),
            pg: { base: win.pgBase, word: win.pgWord, toks: Pg.pack(t), h: v.h, l: v.l, plain: win.pgText(v, win.pgBase) } });
        var cap = Math.max(10, win.historyMax);
        if (next.length > cap) next = next.slice(0, cap);
        win.tape = next;
        win.recallIdx = -1;
        win.markMine();
        if (win.copyOnEquals) Run.copy(win.pgText(v, win.pgBase), null, function (why) { win.note(qsTr("Couldn't copy the result — %1").arg(why)); });
    }

    function pgShiftOp(dir) {
        var k = win.pgShift;
        win.pgOp(dir === "L" ? (k === "rot" ? "ROL" : k === "rotc" ? "RCL" : "LSH")
                             : (k === "rot" ? "ROR" : k === "rotc" ? "RCR" : k === "logic" ? "RSHL" : "RSH"));
    }
    function pgPress(k) {
        if (k.length === 1 && Pg.digitVal(k) >= 0) { win.pgDigit(k); return; }
        switch (k) {
        case "clr": win.pgClear(); return;
        case "⌫": win.pgBackspace(); return;
        case "=": win.pgEquals(); return;
        case "±": win.pgUnary(function (v) { return Pg.neg(v, win.pgWord); }); return;
        case "NOT": win.pgUnary(function (v) { return Pg.not(v, win.pgWord); }); return;
        case "(": case ")": win.pgParen(k); return;
        case "+": win.pgOp("ADD"); return;
        case "−": win.pgOp("SUB"); return;
        case "×": win.pgOp("MUL"); return;
        case "÷": win.pgOp("DIV"); return;
        case "MOD": case "AND": case "OR": case "XOR": case "NAND": case "NOR": win.pgOp(k); return;
        case "LSH": win.pgShiftOp("L"); return;
        case "RSH": win.pgShiftOp("R"); return;
        case "bits": win.pgBits = !win.pgBits; return;
        }
        if (/^w(64|32|16|8)$/.test(k)) { win.pgSetWord(Number(k.slice(1))); return; }
        if (/^s(arith|logic|rot|rotc)$/.test(k)) { win.pgShift = k.slice(1); win.markDirty(); return; }
    }
    // a keyboard press in programmer mode; true when it was used. (Enter, Esc, Backspace, Delete, F9, Ctrl+ keys are shared and handled above.)
    function pgKey(e) {
        var bases = {}; bases[Qt.Key_F5] = 16; bases[Qt.Key_F6] = 10; bases[Qt.Key_F7] = 8; bases[Qt.Key_F8] = 2;
        var words = {}; words[Qt.Key_F12] = 64; words[Qt.Key_F2] = 32; words[Qt.Key_F3] = 16; words[Qt.Key_F4] = 8;
        if (bases[e.key] !== undefined) { win.pgSetBase(bases[e.key]); return true; }
        if (words[e.key] !== undefined) { win.pgSetWord(words[e.key]); return true; }
        var t = e.text;
        if (t.length !== 1) return false;
        if (/[0-9a-fA-F]/.test(t)) { win.press(t.toUpperCase()); return true; }
        var map = { "+": "+", "-": "−", "−": "−", "*": "×", "×": "×", "/": "÷", "÷": "÷",
                    "%": "MOD", "m": "MOD", "M": "MOD", "&": "AND", "|": "OR", "^": "XOR", "~": "NOT", "<": "LSH", ">": "RSH",
                    "n": "NAND", "N": "NAND", "o": "NOR", "O": "NOR", "(": "(", ")": ")", "=": "=" };
        if (map[t] === undefined) return false;
        win.press(map[t]);
        return true;
    }
    function pgSetBase(b) {
        if (b === win.pgBase) return;
        var keep = win.pgHasCur ? Pg.parse(win.pgCur, win.pgBase, win.pgWord).v : null;
        win.pgBase = b;
        if (keep !== null) win.pgSetCur(keep);
        win.markDirty();
        padFocus.forceActiveFocus();
    }
    // a smaller word cuts the high bits off; a larger one keeps the bit pattern (zero-extended)
    function pgSetWord(w) {
        if (w === win.pgWord) return;
        var keep = win.pgHasCur ? Pg.parse(win.pgCur, win.pgBase, win.pgWord).v : null;
        win.pgWord = w;
        win.pgVal = Pg.mask(win.pgVal, w);
        var t = win.pgToks.slice();
        for (var i = 0; i < t.length; i++) if (t[i].t === "n") t[i] = { t: "n", v: Pg.mask(t[i].v, w) };
        win.pgToks = t;
        if (win.pgRepeat) win.pgRepeat = { o: win.pgRepeat.o, rhs: Pg.mask(win.pgRepeat.rhs, w) };
        if (keep !== null) win.pgSetCur(Pg.mask(keep, w));
        win.markDirty();
        padFocus.forceActiveFocus();
    }
    function pgFlip(i) {
        if (i < 0 || i >= win.pgWord) return;
        var v;
        if (win.pgAwait) { v = win.pgVal; win.pgFresh(); } else v = win.pgShown;
        var last = win.pgLast();
        if (last && (last.t === "n" || last.t === ")")) return;
        win.pgSetCur(Pg.flip(v, i, win.pgWord));
        win.pgReplace = true;
        padFocus.forceActiveFocus();
    }
    function pgLoadValue(v) {
        if (win.pgAwait) win.pgFresh();
        var last = win.pgLast();
        if (last && (last.t === "n" || last.t === ")")) return;
        win.pgSetCur(Pg.mask(v, win.pgWord));
        win.pgReplace = true;
    }
    function pgLoadNumber(n) { win.pgLoadValue(Pg.fromNumber(n, win.pgWord)); }
    function pgCopy(b, prefixed) {
        var t = win.pgText(win.pgShown, b);
        win.copyText((prefixed ? Pg.prefix(b) : "") + t);
    }
    function pgPaste(raw) {
        var c = Pg.cleanPaste(raw, win.pgBase);
        if (c.text === "") { win.note(qsTr("There are no numbers on the clipboard.")); return; }
        if (c.text.length > 80) { win.note(qsTr("The clipboard text is too long to paste.")); return; }
        var b = c.base, r = Pg.parse(c.text, b, win.pgWord);
        if (!r.ok && b === win.pgBase && /^-?[0-9]+$/.test(c.text)) { b = 10; r = Pg.parse(c.text, 10, win.pgWord); }
        if (!r.ok) { win.note(qsTr("The clipboard does not hold a number.")); return; }
        if (win.pgAwait) win.pgFresh();
        var last = win.pgLast();
        if (last && (last.t === "n" || last.t === ")")) return;
        var keepToks = win.pgToks;
        win.pgBase = b;
        win.pgToks = keepToks;
        win.pgSetCur(r.v);
        win.pgReplace = true;
    }
    // the copy items shared by the display and the base rows
    function pgMenu(first) {
        var items = [];
        if (first) items.push(first);
        var rows = win.pgRows;
        for (var i = 0; i < rows.length; i++) {
            (function (r) {
                items.push({ label: qsTr("Copy ") + r.name + "  " + (r.plain.length > 18 ? r.plain.slice(0, 17) + "…" : r.plain),
                             action: function () { win.pgCopy(r.b, false); } });
            })(rows[i]);
        }
        items.push({ label: qsTr("Copy HEX with 0x prefix"), action: function () { win.pgCopy(16, true); } });
        items.push({ label: qsTr("Copy all four bases"), action: function () {
            var l = [];
            for (var j = 0; j < rows.length; j++) l.push(rows[j].name + " " + rows[j].plain);
            win.copyText(l.join("\n"));
        } });
        items.push({ label: qsTr("Paste"), action: function () { win.pasteNumber(); } });
        return items;
    }

    // ── history entries remember their base and word ────────────────────────
    function cleanPg(x) {
        if (!x || typeof x !== "object" || !Array.isArray(x.toks)) return null;
        if ([16, 10, 8, 2].indexOf(x.base) < 0 || [64, 32, 16, 8].indexOf(x.word) < 0) return null;
        return { base: x.base, word: x.word, toks: x.toks, h: Number(x.h) >>> 0, l: Number(x.l) >>> 0, plain: String(x.plain || "") };
    }
    function entryCopyText(e) { return e.pg ? e.pg.plain : (e.raw || String(e.result).replace(/,/g, "")); }
    // tapping a line uses its answer: a programmer line brings its base and word back with it
    function useEntry(e) {
        if (!e) return;
        if (e.pg) {
            if (!win.prog) { win.reuse(e.raw); return; }
            win.pgWord = e.pg.word; win.pgBase = e.pg.base;
            win.pgVal = Pg.mask(Pg.mk(e.pg.h, e.pg.l), e.pg.word);
            win.pgLoadValue(win.pgVal);
            win.panelOpen = false;
            return;
        }
        win.reuse(e.raw || String(e.result).replace(/,/g, ""));
    }
    function editEntry(e) {
        if (!e) return;
        if (!e.pg) { win.editSum(e.expr); return; }
        win.setMode("programmer");
        win.pgWord = e.pg.word; win.pgBase = e.pg.base;
        win.pgFresh();
        var t = Pg.unpack(e.pg.toks, e.pg.word);
        win.pgToks = t;
        var last = t.length ? t[t.length - 1] : null;
        if (last && last.t === "n") { win.pgToks = t.slice(0, -1); win.pgSetCur(last.v); win.pgVal = last.v; }
        win.panelOpen = false;
    }

    // ── keyboard ────────────────────────────────────────────────────────────
    function handleKey(e) {
        var t = e.text;
        var ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        var shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        if (ctrl) {
            switch (e.key) {
            case Qt.Key_C: if (win.mode === "graph") { graphMode.copyTrace(); break; } win.copyResult(); break;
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
            case Qt.Key_4: win.setMode("programmer"); break;
            case Qt.Key_5: win.setMode("graph"); break;
            default: return;
            }
            e.accepted = true;
            return;
        }
        if (win.mode === "graph") return;
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { win.press("="); e.accepted = true; return; }
        if (e.key === Qt.Key_Escape) {
            if (win.panelOpen) win.panelOpen = false; else win.pressClear();
            e.accepted = true; return;
        }
        if (e.key === Qt.Key_Delete) { win.pressClear(); e.accepted = true; return; }
        if (e.key === Qt.Key_Backspace) { win.press("\u232B"); e.accepted = true; return; }
        if (e.key === Qt.Key_F9) { win.press("\u00B1"); e.accepted = true; return; }
        if (e.key === Qt.Key_Up) { if (win.mode !== "convert" && !win.prog) { win.recall(1); e.accepted = true; } return; }
        if (e.key === Qt.Key_Down) { if (win.mode !== "convert" && !win.prog) { win.recall(-1); e.accepted = true; } return; }
        if (win.prog) { if (win.pgKey(e)) e.accepted = true; return; }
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
        else if (t === "C" || (t === "c" && win.mode === "standard")) win.pressClear();   // C clears like the C key; Standard has no typed names, Sci keeps lowercase c for cos / cbrt / ceil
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
            { label: qsTr("Entries"), value: win.stateUnread && t.length === 0 ? "\u2014" : String(t.length) },
            { label: qsTr("Highest"), value: hi === null ? "" : win.shortFmt(hi) },
            { label: qsTr("Lowest"), value: lo === null ? "" : win.shortFmt(lo) }
        ];
    }

    // ── saving and loading what should outlive the window ────────────────────
    function statePath() { return (Quickshell.env("HOME") || "") + "/.local/state/nyxus/calculator.json"; }
    function markDirty() { saveTimer.restart(); }
    // the saved file could not be read: do NOT write over it (the tape, memory and graphs in it would be lost).
    // The block lifts when a good read happens. When the person makes something new themselves (a sum, a stored value),
    // the unread file is put aside first, under its own name, and saving begins again (T-0255).
    property bool stateFailed: false
    property bool stateUnread: false        // what the History panel says until there is a new entry
    property bool stateMoving: false
    function markMine() {
        if (!win.stateFailed) { win.markDirty(); return; }
        if (win.stateMoving) return;
        win.stateMoving = true;
        var aside = win.statePath().replace(/\.json$/, "") + "-unread-" + Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss-zzz") + ".json";
        Run.cmd(["mv", "-T", "--", win.statePath(), aside], function () {
            win.stateMoving = false;
            win.stateFailed = false;
            win.markDirty();
            win.note(qsTr("The unread history was kept as a file of its own."));
        }, function (why) {
            win.stateMoving = false;
            win.note(qsTr("Nothing is saved: the unread history could not be put aside."));
        });
    }
    function stateReadFailed() {
        win.stateFailed = true;
        win.stateUnread = true;           // said under the display and in the History panel for as long as it is so
    }
    function writeState() {
        if (win.stateFailed) return;
        var doc = {
            v: 1,
            mode: win.mode,
            cat: win.cvCatId,
            prefs: win.cvPrefs,
            mem: win.memList,
            pg: { base: win.pgBase, word: win.pgWord, shift: win.pgShift },
            graph: graphMode.dump(),
            tape: win.keepHistory ? win.tape.slice(0, Math.max(10, win.historyMax)) : []
        };
        stateFile.setText(JSON.stringify(doc));
    }
    property string lastMode: "standard"
    property bool startApplied: false
    function applyStartMode() {
        var start = SettingsStore.stringValue("app_calc_start_mode", "Last used");
        win.mode = start === "Standard" ? "standard" : start === "Scientific" ? "scientific"
                 : start === "Convert" ? "convert" : start === "Programmer" ? "programmer" : start === "Date" ? "date" : start === "Graph" ? "graph" : win.lastMode;
        win.startApplied = true;
    }
    function readState(text) {
        var d;
        try { d = JSON.parse(text); } catch (e) { win.stateReadFailed(); return; }
        if (!d || d.v !== 1) { win.stateReadFailed(); return; }
        win.stateFailed = false;
        win.stateUnread = false;
        if (d.mode === "standard" || d.mode === "scientific" || d.mode === "convert" || d.mode === "programmer" || d.mode === "date" || d.mode === "graph") win.lastMode = d.mode;
        if (d.graph) graphMode.load(d.graph);
        if (d.pg && typeof d.pg === "object") {
            if ([16, 10, 8, 2].indexOf(d.pg.base) >= 0) win.pgBase = d.pg.base;
            if ([64, 32, 16, 8].indexOf(d.pg.word) >= 0) win.pgWord = d.pg.word;
            if (["arith", "logic", "rot", "rotc"].indexOf(d.pg.shift) >= 0) win.pgShift = d.pg.shift;
        }
        if (!win.startApplied) win.applyStartMode();
        if (typeof d.cat === "string") win.cvCatId = d.cat;
        if (d.prefs && typeof d.prefs === "object") win.cvPrefs = d.prefs;
        if (Array.isArray(d.mem)) win.memList = d.mem.filter(function (x) { return typeof x === "number" && isFinite(x); });
        if (Array.isArray(d.tape) && win.keepHistory)
            win.tape = d.tape.filter(function (x) { return x && typeof x.expr === "string" && typeof x.result === "string"; })
                             .map(function (x) { return { expr: x.expr, result: x.result, raw: String(x.raw || ""), at: Number(x.at || 0), pg: win.cleanPg(x.pg) }; });
    }

    Timer { id: startTimer; interval: 300; onTriggered: if (!win.startApplied) win.applyStartMode() }
    Component.onCompleted: {
        startTimer.start();
        Quickshell.execDetached(["mkdir", "-p", (Quickshell.env("HOME") || "") + "/.local/state/nyxus",
                                 (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/nyxus"]);
    }
    onVisibleChanged: if (win.visible) padFocus.forceActiveFocus()

    FileView {
        id: stateFile
        path: win.statePath()
        printErrors: false
        atomicWrites: true
        onLoaded: win.readState(stateFile.text())
        // a missing file is the first run; anything else is a real read failure, and writing then would lose the file
        onLoadFailed: function (error) { if (error !== FileViewError.FileNotFound) win.stateReadFailed(); }
        onSaveFailed: win.note(qsTr("The history could not be saved."))
    }
    // the rates feed: cached by calc-rates.py, so it still works offline. The SAME place the helper writes:
    // $XDG_CACHE_HOME/nyxus/rates.json, ~/.cache when that is unset. A bad read keeps the good feed in memory.
    FileView {
        id: ratesFile
        path: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/nyxus/rates.json"
        printErrors: false
        watchChanges: true
        onFileChanged: ratesFile.reload()
        onLoaded: {
            var d;
            try { d = JSON.parse(ratesFile.text()); } catch (e) { win.ratesFailed = true; return; }
            if (d && d.base && d.rates) { win.ratesFeed = d; win.ratesFailed = false; }
            else win.ratesFailed = true;
        }
        // a missing file only means no rates were fetched yet; anything else is a real read failure
        onLoadFailed: function (error) { win.ratesFailed = error !== FileViewError.FileNotFound; }
    }
    Connections {
        target: win
        function onCvCatIdChanged() { if (win.cvCatId === "currency") win.fetchRates(false); }
    }
    Connections {
        target: Bus
        function onCalculatorOpenChanged() { if (Bus.calculatorOpen && win.cvCatId === "currency") win.fetchRates(false); }
    }
    Timer { id: saveTimer; interval: 700; onTriggered: win.writeState() }
    Timer { id: flashTimer; interval: 140; onTriggered: win.flashKey = "" }
    Timer { id: noticeTimer; interval: 1400; onTriggered: win.notice = "" }

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "calculator"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.calculatorOpen = true;
            return "calculator";
        }
        function dismiss(): string {
            win.dismiss();
            return "hidden";
        }
        // test hooks
        function datestate(): string { return dateMode.state(); }
        function graphstate(): string { return graphMode.state(); }
        function graphset(it: string): string { var k = it.indexOf("="), i = Number(it.slice(0, k)), t = it.slice(k + 1); while (graphMode.fns.length <= i) graphMode.addFn(""); graphMode.setText(i, t); graphMode.fns = graphMode.fns.map(function (f) { return { t: f.t, on: f.on, ci: f.ci }; }); return graphMode.state(); }
        function graphview(x: string, y: string, ppu: string): string { graphMode.cx = Number(x); graphMode.cy = Number(y); graphMode.ppu = Number(ppu); graphMode.viewMoved(); return graphMode.state(); }
        function press(k: string): string { win.press(k); return win.expr + " | " + win.bigText; }
        function back(): string { win.backspace(); return win.expr; }
        function copy(): string { win.copyResult(); return "copied " + win.lastRaw; }
        function paste(): string { win.pasteNumber(); return "pasting"; }
        function reuse(raw: string): string { win.reuse(raw); return win.expr; }
        function refreshRates(): string { win.fetchRates(true); return win.ratesState; }
        function ratesNow(): string { return win.ratesState + " | " + win.ratesFrom() + " | " + (win.cvCat.needsFeed ? "nofeed" : "feed"); }
        function cat(id: string): string { win.cvSelectCat(id); return win.cvCatId + " | " + win.ratesState; }
        function mode(m: string): string { win.setMode(m); return win.mode; }
        function state(): string { return win.expr + " | " + win.bigText + " | raw=" + win.lastRaw + " | tape=" + win.tape.length + " | mem=" + win.memList.length; }
        function dump(): string { return win.dump(); }
        function menuitems(): string { return JSON.stringify(win.pgMenu(null).map(function (m) { return m.label; })); }
        function menucall(i: string): string { var m = win.pgMenu(null); m[Number(i)].action(); return m[Number(i)].label; }
        function pastetext(s: string): string { win.acceptPaste(s); return win.bigText; }
        function clear(): string { win.pressClear(); return win.bigText; }
        function base(b: string): string { win.pgSetBase(Number(b)); return Pg.baseName(win.pgBase); }
        function word(w: string): string { win.pgSetWord(Number(w)); return Pg.wordName(win.pgWord); }
        function shift(k: string): string { win.pgShift = k; return win.pgShift; }
        function flip(i: string): string { win.pgFlip(Number(i)); return win.pgBig; }
        function bits(on: string): string { win.pgBits = on === "1" || on === "true"; return String(win.pgBits); }
        function type(s: string): string { win.typeText(s); return win.exprText + " | " + win.bigText; }
        function panel(on: string): string { win.panelOpen = on === "1"; return String(win.panelOpen); }
        function tape(): string { return JSON.stringify(win.tape); }
        function useEntry(i: string): string { win.useEntry(win.tape[Number(i)]); return win.exprText + " | " + win.bigText; }
        function editEntry(i: string): string { win.editEntry(win.tape[Number(i)]); return win.exprText + " | " + win.bigText; }
    }

    // wl-paste, through the same `command -v` guard Run.qml uses: a binary that cannot start never reports
    // an exit, so a missing wl-paste would otherwise stay silent. Exit 1 is wl-paste's own "nothing to paste".
    Process {
        id: pasteProc
        running: false
        property bool failed: false
        command: ["sh", "-c", 'command -v wl-paste >/dev/null 2>&1 || exit 127; exec wl-paste -n']
        stdout: StdioCollector {
            onStreamFinished: if (!pasteProc.failed) win.acceptPaste(this.text)
        }
        onExited: function (code) {
            if (code === 0) return;
            pasteProc.failed = true;
            win.note(code === 127 ? qsTr("wl-paste is not installed.") : qsTr("The clipboard is empty."));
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
        property bool cu: false                     // programmer: the chosen state is a thin copper accent, not the accent fill
        property int fontPx: Theme.typePx(22)
        signal tapped()

        readonly property real bw: 1                // the kit's control border: SetButton, AppSeg and AppStat all draw 1 logical px
        readonly property bool hot: keyHov.hovered || tap.pressed || key.lit
        readonly property bool flat: key.role === "mem"
        readonly property bool soft: key.role === "fun" || key.role === "aux"
        readonly property bool prize: key.role === "equals"
        readonly property int rad: key.role === "chip" || key.role === "mem" ? Theme.r1
                                 : key.height <= 40 ? Theme.r1 : Theme.r2
        // the curve the face really draws (the look's plate has its own radius): what is laid over a key takes this one
        readonly property real faceRad: (Theme.rose || Theme.mxBleed) ? (key.height <= 40 ? Theme.rIn : Theme.rPlate) : key.rad
        readonly property bool down: (tap.pressed || key.lit) && !key.dim

        // T-0103, the instrument's touch: a key gives under the finger (it sinks 3 % and is back in an instant)
        scale: key.down ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }

        RoseFace { bare: Theme.mxBleed; SwaPlate {}
            on: key.prize || key.on; hot: keyHov.hovered && !key.dim; pressed: tap.pressed || key.lit; roseRadius: key.height <= 40 ? Theme.rIn : Theme.rPlate; small: key.height <= 40
            id: face
            anchors.fill: parent
            radius: key.rad
            visible: !key.flat
            color: key.cu && key.on ? Theme.soften(Theme.swaWeave, 0.14)
                 : key.prize || key.on ? Theme.soften(Theme.swaAccFill, 0.30)
                 : key.soft ? Theme.soften(Theme.swaWashInk, Theme.aFaint)
                 : key.role === "chip" ? Theme.soften(Theme.swaWashDim, 0.08)
                 : Theme.soften(Theme.swaWashDim, Theme.aWash)
            border.width: key.bw
            border.color: key.cu && key.on ? Theme.swaWeave
                        : key.prize || key.on ? Theme.soften(Theme.swaAccFill, 0.9)
                        : key.soft ? Theme.soften(Theme.swaSeamInk, key.hot ? Theme.aFocus : Theme.aRule)
                        : Theme.soften(Theme.swaSeamInk, key.hot ? Theme.aFocus : Theme.aStrong)
            opacity: key.dim ? 0.4 : 1
        }
        Loader { active: !Theme.rose; visible: active; anchors.fill: parent
            sourceComponent: HoverWash {
                radius: key.rad
                hovered: keyHov.hovered && !key.dim
                pressed: tap.pressed || key.lit
            } }
        // T-0103, the key hierarchy, readable at a glance. Every key is light on the one glass, never a slab of its own:
        // a DIGIT is the glass itself with light along its upper edge; the OPERATOR column stands on velvet plum, lit
        // from above (the plum Mail's crest and Calendar's today stand on); EQUALS is the hero, the deepest plum inside
        // a crisp ring of the light.
        Rectangle {
            id: opVelvet
            visible: key.role === "op" && !key.flat && !Theme.mxBleed
            anchors.fill: parent
            radius: key.faceRad
            antialiasing: true
            readonly property real lift: keyHov.hovered && !key.dim ? 1 : 0
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.58 + 0.26 * opVelvet.lift) }
                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.12 + 0.12 * opVelvet.lift) }
            }
            // T-0185: in the black-from-the-glass look the pool is the Control Board's wine (Theme.poolGlass), laid thin,
            // so an operator is told from a digit by that breath of wine, its thin pale rim and its white sign
            border.width: Theme.mxBleed ? key.bw : 0
            border.color: Theme.mbA(0.16 + 0.22 * opVelvet.lift)
            opacity: key.dim ? 0.4 : 1
        }
        Rectangle {
            id: heroRing
            visible: key.prize && !Theme.mxBleed
            anchors.fill: parent
            radius: key.faceRad
            antialiasing: true
            readonly property real lift: key.down ? 1 : (keyHov.hovered ? 0.6 : 0)
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.86 + 0.14 * heroRing.lift) }
                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.30 + 0.20 * heroRing.lift) }
            }
            border.width: key.bw
            border.color: Theme.soften(Theme.swaAccFill, key.down ? 1 : (keyHov.hovered ? 0.86 : 0.58))
            // the point of light the chosen thing wears, in the look's white (on the plum the accent's own dot is lost)
            Rectangle {
                anchors.right: parent.right; anchors.rightMargin: Theme.s4 - 1
                anchors.top: parent.top; anchors.topMargin: Theme.s3
                width: 5; height: 5; radius: 2.5
                antialiasing: true
                color: Theme.mbA(0.92)
            }
        }
        // T-0218, on the black glass: matte. A key is the glass inside the Board's wine line: thin on a digit, whole on an
        // operator, awake under the pointer. EQUALS is the one filled key, flat wine with no lit edge.
        Rectangle {
            id: wineKey
            visible: Theme.mxBleed && !key.flat && key.role !== "chip"
            anchors.fill: parent
            radius: key.faceRad
            antialiasing: true
            readonly property bool awake: keyHov.hovered && !key.dim || key.down
            color: Theme.soften(Theme.wineLine, key.prize ? (wineKey.awake ? 0.95 : 0.72) : 0)
            border.width: key.bw
            border.color: Theme.highContrast ? (wineKey.awake ? Theme.mbW : Theme.hcEdge)
                        : key.prize || wineKey.awake ? Theme.wineGraph
                        : Theme.soften(Theme.wineLine, key.role === "op" ? 1 : key.soft ? 0.72 : 0.5)
            opacity: key.dim ? 0.4 : 1
            Behavior on border.color { enabled: !Theme.stillMotion; ColorAnimation { duration: Theme.durHover } }
        }
        // the key light: light catching the key's upper edge, gone before the corners. Faint on a digit at rest, plain
        // on the plum keys, bright under the pointer.
        Rectangle {
            id: keyLight
            visible: !key.flat && key.role !== "chip" && !Theme.mxBleed
            x: Math.round(key.faceRad)
            y: key.prize ? 1 : 0
            width: parent.width - 2 * x
            height: 1
            opacity: key.dim ? 0.25 : 1
            readonly property real a: keyHov.hovered && !key.dim ? 0.62 : (key.prize ? 0.5 : (key.role === "op" ? 0.30 : 0.13))
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.mbA(0) }
                GradientStop { position: 0.5; color: Theme.mbA(keyLight.a) }
                GradientStop { position: 1.0; color: Theme.mbA(0) }
            }
        }
        // the press light: every key answers the finger with a breath of white
        Rectangle {
            id: pressLight
            visible: !key.flat
            anchors.fill: parent
            radius: key.faceRad
            color: Theme.mbA(1)
            opacity: key.down ? 0.07 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durInstant } }
        }
        Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: key.caption
            color: key.cu && key.on ? Theme.swaWeaveGlow
                 : key.role === "op" ? Theme.swaAccInk
                 : key.flat ? (key.dim ? Theme.swaTextLabel : Theme.swaTextSoft)
                 : key.role === "aux" ? Theme.swaTextSoft
                 : Theme.swaTextValue
            opacity: key.dim ? (Theme.rose ? 0.74 : 0.5) : 1
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: key.flat || key.role === "chip" ? Theme.tLabel
                          : Math.min(key.fontPx, Math.max(Theme.tLabel, Math.round(key.height * 0.68)))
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
                cu: modelData.e.cu === true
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
        RoseFace { bare: Theme.mxBleed; SwaPlate { point: false }
            small: true; on: chip.on; hot: chipHov.hovered && !chip.quiet; pressed: chipTap.pressed; visible: !Theme.rose || !chip.quiet || chip.on
            anchors.fill: parent
            radius: Theme.r1
            color: chip.on ? Theme.soften(Theme.swaAccFill, 0.30) : chip.quiet ? "transparent" : Theme.soften(Theme.swaWashDim, 0.08)
            border.width: chip.bw
            border.color: chip.on ? Theme.soften(Theme.swaAccFill, 0.9)
                        : chip.quiet ? "transparent" : Theme.soften(Theme.swaSeamInk, chipHov.hovered ? Theme.aFocus : 0.6)
        }
        Loader { active: !Theme.rose; visible: active; anchors.fill: parent
            sourceComponent: HoverWash { radius: Theme.r1; hovered: chipHov.hovered && !chip.quiet; pressed: chipTap.pressed } }
        Text {
            id: label
            anchors.centerIn: parent
            width: Math.min(implicitWidth, chip.width - 2 * Theme.s4)
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
            text: chip.text
            color: chip.on ? Theme.swaTextValue : Theme.swaTextSoft
            font.family: Theme.swaNum; font.features: Theme.swaTnum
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

        // Convert, Date and Graph have no display, so "Copied" and its kin were invisible there: the same
        // words show in a small chip under the mode bar's right end. The display's own notice is unchanged.
        Item {
            id: floatNotice
            readonly property bool away: win.mode === "convert" || win.mode === "date" || win.mode === "graph"
            property string kept: ""
            readonly property bool shown: floatNotice.away && win.notice !== ""
            readonly property bool confirmed: floatNotice.kept === qsTr("Copied") || floatNotice.kept === qsTr("Point copied")
            anchors.right: parent.right
            y: modeBar.height + Theme.s3
            z: 40
            width: fnRow.implicitWidth + 2 * Theme.s4
            height: 22
            visible: opacity > 0.01
            opacity: floatNotice.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
            Connections {
                target: win
                function onNoticeChanged() { if (win.notice !== "") floatNotice.kept = win.notice; }
            }
            Rectangle {
                anchors.fill: parent
                radius: Theme.r1
                color: Qt.rgba(Theme.swaSurface.r, Theme.swaSurface.g, Theme.swaSurface.b, 0.85)
                border.width: win.faceBorder
                border.color: Theme.soften(Theme.swaSeamInk, 0.6)
            }
            Row {
                id: fnRow
                anchors.centerIn: parent
                spacing: Theme.s2
                NyxIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: floatNotice.confirmed
                    name: "check"; size: 12
                    color: Theme.swaOkMi
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: floatNotice.kept
                    width: Math.min(implicitWidth, win.width - 2 * Theme.s6 - 2 * Theme.s4)
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: floatNotice.confirmed ? Theme.swaTextValue : Theme.swaTextSoft
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tCaption + 1
                    renderType: Theme.textCrisp
                }
            }
        }

        ColumnLayout {
            id: page
            anchors.fill: parent
            spacing: Theme.s4

            // ── mode bar ────────────────────────────────────────────────────
            AppBar {
                id: modeBar
                Layout.fillWidth: true
                AppSeg {
                    small: win.width < 480
                    tight: true
                    options: [
                        { value: "standard", label: qsTr("Standard") },
                        { value: "scientific", label: qsTr("Sci") },
                        { value: "programmer", label: qsTr("Prog") },
                        { value: "convert", label: qsTr("Convert") },
                        { value: "date", label: qsTr("Date") },
                        { value: "graph", label: qsTr("Graph") }
                    ]
                    value: win.mode
                    onSelected: function (v) { win.setMode(v); }
                }
            }

            // ── display (standard / scientific) ─────────────────────────────
            Item {
                id: display
                Layout.fillWidth: true
                Layout.preferredHeight: win.prog ? 92 : win.displayH
                visible: win.mode !== "convert" && win.mode !== "date" && win.mode !== "graph"

                MatteWell { mx: Theme.mx; anchors.fill: parent; radius: Theme.r2 }      // Midnight Ink: the display is a well
                BoardFrame { anchors.fill: parent; pool: false }                       // T-0218: the display is the app's first card

                // ── the display stage (T-0103) ──────────────────────────────────────────────────
                // The figure stands on a line of light. The line is faint while the display rests, wakes as a sum is
                // typed (the live answer above it is the preview) and is at full strength when "=" has landed the
                // answer, with one soft swell at that moment. A copy runs a spark along it, so the hand knows the
                // number left for the clipboard without reading a word. Kept clear of the well's corners.
                readonly property bool answered: win.errText === "" && (win.prog ? win.pgAwait : win.awaiting)
                readonly property bool typing: !display.answered && (win.prog ? win.pgHasCur : win.expr !== "")
                property real swell: 0                    // 1 at the moment an answer lands, back to 0 as it settles
                property real spark: -1                   // 0..1 along the line while a copy is confirmed, else -1
                onAnsweredChanged: if (display.answered) landSwell.restart()
                NumberAnimation { id: landSwell; target: display; property: "swell"; from: 1; to: 0; duration: Theme.durSettle; easing.type: Easing.OutCubic }
                NumberAnimation { id: copySpark; target: display; property: "spark"; from: 0; to: 1; duration: Theme.durSettle; easing.type: Easing.OutQuad
                                  onFinished: display.spark = -1 }
                Connections {
                    target: win
                    function onNoticeChanged() {
                        if (win.notice !== "") noticeRow.kept = win.notice;
                        if (win.notice === qsTr("Copied")) copySpark.restart();
                    }
                }
                // the pool the figure stands in: velvet plum rising from the line under the answer, strongest where the
                // figure is and gone before it meets an edge of the display. It deepens as a sum is typed and is full
                // when the answer has landed.
                Shape {
                    id: figurePool
                    readonly property real reach: Math.min(display.width * 0.46, display.height - Theme.s3 - 1)
                    x: Math.round(display.width - Theme.s5 - 0.24 * display.width - figurePool.reach)
                    y: display.height - Theme.s3 - 1 - figurePool.reach
                    width: 2 * figurePool.reach
                    height: figurePool.reach
                    visible: !win.prog && !Theme.mxBleed      // T-0185: no glow behind the figure on the black glass (1.0 had none)
                    // (the swell: one breath of extra depth at the moment an answer lands)
                    opacity: win.errText !== "" ? 0.25 : Math.min(1, (display.answered ? 0.82 : (display.typing ? 0.66 : 0.46)) + 0.18 * display.swell)
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: figurePool.reach; centerY: figurePool.reach
                            centerRadius: figurePool.reach
                            focalX: centerX; focalY: centerY
                            GradientStop { position: 0.0; color: Theme.soften(Theme.calTodayPool, 0.62) }
                            GradientStop { position: 0.5; color: Theme.soften(Theme.calTodayPool, 0.22) }
                            GradientStop { position: 1.0; color: Theme.soften(Theme.calTodayPool, 0) }
                        }
                        startX: 0; startY: 0
                        PathLine { x: 2 * figurePool.reach; y: 0 }
                        PathLine { x: 2 * figurePool.reach; y: figurePool.reach }
                        PathLine { x: 0; y: figurePool.reach }
                        PathLine { x: 0; y: 0 }
                    }
                }
                Item {
                    id: resultGlow
                    x: Theme.s5
                    y: display.height - Theme.s3 - height
                    width: display.width - 2 * Theme.s5
                    height: 28
                    opacity: win.errText !== "" ? 0.10 : (display.answered ? 0.95 : (display.typing ? 0.50 : 0.16))
                    Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                    // the line itself
                    Rectangle {
                        y: parent.height - 1
                        width: parent.width
                        height: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.mbA(0) }
                            GradientStop { position: 0.72; color: Theme.mxBleed ? Theme.wineGraph : Theme.mbA(0.78) }
                            GradientStop { position: 1.0; color: Theme.mbA(Theme.mxBleed ? 0 : 0.10) }
                        }
                    }
                    // the copy spark: a short run of the light along the line
                    Rectangle {
                        visible: display.spark >= 0
                        y: parent.height - 2
                        x: Math.round((parent.width - width) * Math.max(0, display.spark))
                        width: 56
                        height: 3
                        radius: 1.5
                        opacity: display.spark < 0 ? 0 : 1 - display.spark * display.spark
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.mbA(0) }
                            GradientStop { position: 0.5; color: Theme.soften(Theme.swaOkMi, 0.95) }
                            GradientStop { position: 1.0; color: Theme.mbA(0) }
                        }
                    }
                }

                RowLayout {
                    id: chipRow
                    x: Theme.s5
                    y: Theme.s4
                    width: parent.width - 2 * Theme.s5
                    height: 22
                    spacing: Theme.s3
                    DispChip { visible: !win.prog; text: win.degrees ? qsTr("DEG") : qsTr("RAD"); onTapped: win.toggleAngle() }
                    DispChip {
                        visible: win.prog && win.pgShift === "rotc"
                        text: qsTr("CARRY ") + (win.pgCarry ? "1" : "0")
                        on: win.pgCarry
                        onTapped: win.pgCarry = !win.pgCarry
                    }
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
                    // the history tape: it lives with the display (it is only there in the modes that have a tape), not on
                    // the six-mode row, where a button at the right end covered "Graph"
                    DispChip { text: qsTr("HISTORY"); quiet: !win.panelOpen; on: win.panelOpen; onTapped: win.togglePanel("history") }
                    DispChip { text: qsTr("COPY"); quiet: true; onTapped: win.copyResult() }
                }

                Text {
                    id: exprLine
                    x: Theme.s5
                    y: chipRow.y + chipRow.height + Theme.s3
                    width: parent.width - 2 * Theme.s5
                    height: 22
                    textFormat: Text.PlainText
                    text: win.exprText === "" ? " " : win.exprText
                    color: (win.prog ? win.pgAwait : win.awaiting) ? Theme.swaTextSoft : Theme.swaTextValue
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tHead
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideLeft
                    maximumLineCount: 1
                    wrapMode: Text.NoWrap
                    renderType: Theme.textCrisp
                    opacity: noticeRow.shown ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
                }
                // the transient word ("Copied", or why a copy failed). T-0103: it fades in and out instead of blinking, and a
                // confirmed copy carries a tick that springs in beside it. `kept` holds the words while they fade.
                // T-0255: it takes the line of the sum for that moment. Between the chips a sentence was cut in the small
                // window, and it pushed HISTORY and COPY off the display.
                Row {
                    id: noticeRow
                    property string kept: ""
                    readonly property bool shown: win.notice !== ""
                    readonly property bool confirmed: noticeRow.kept === qsTr("Copied")
                    anchors.right: exprLine.right
                    anchors.verticalCenter: exprLine.verticalCenter
                    visible: opacity > 0.01
                    opacity: noticeRow.shown ? 1 : 0
                    spacing: Theme.s2
                    Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
                    NyxIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: noticeRow.confirmed
                        name: "check"; size: 12
                        color: Theme.swaOkMi
                        scale: noticeRow.shown ? 1 : 0.4
                        Behavior on scale { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutBack } }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: noticeRow.kept
                        width: Math.min(implicitWidth, exprLine.width)
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        color: noticeRow.confirmed ? Theme.swaTextValue : Theme.swaTextSoft
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                }
                Text {
                    id: bigLine
                    x: Theme.s5
                    y: exprLine.y + exprLine.height + Theme.s2
                    width: parent.width - 2 * Theme.s5
                    height: parent.height - y - Theme.s4
                    textFormat: Text.PlainText
                    text: win.bigText
                    color: win.errText !== "" ? Theme.swaDangerMi : (win.prog ? (win.pgAwait || win.pgHasCur) : win.awaiting) ? Theme.swaTextValue : Theme.swaTextSoft
                    elide: win.prog ? Text.ElideLeft : Text.ElideNone
                    font.family: Theme.swaNum
                    font.pixelSize: win.errText !== "" ? Theme.tTitle : Theme.typePx(win.prog ? 30 : win.heroPx)
                    font.weight: Theme.swaHeroW(Font.Medium)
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
                    onTapped: Menu.openAtPointer(win.prog ? win.pgMenu(null) : [
                        { label: qsTr("Copy the answer"), action: function () { win.copyResult(); } },
                        { label: qsTr("Copy the sum"), action: function () { win.copyText(win.expr !== "" ? win.expr : win.doneExpr); } },
                        { label: qsTr("Paste"), action: function () { win.pasteNumber(); } }
                    ], null, qsTr("Display"), 0, 0)
                }
            }

            // where the tape would stand: a history that is not read is said for as long as it is so (T-0255)
            Text {
                id: tapeUnread
                visible: display.visible && !win.prog && !win.panelOpen && win.stateUnread && win.tape.length === 0
                Layout.fillWidth: true
                Layout.preferredHeight: 24
                Layout.rightMargin: Theme.s3
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: qsTr("The saved history could not be read.")
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }

            // ── the tape ribbon (T-0103) ────────────────────────────────────
            // The paper tape of a desk calculator, folded under the display: the last sum on one line, or (the chevron,
            // or a tap on the count) the last three. A tap on a line puts its answer back on the display, as a tap in
            // the full History panel does; a right-click copies it. It is only there once there is a sum to show, never
            // in the programmer's crowded page, and it folds away while the History panel has the keys' place.
            Item {
                id: tapeRibbon
                objectName: "tapeRibbon"
                readonly property int rowH: 24
                readonly property int rows: win.tapeOpen ? Math.min(win.tapeMax, win.tape.length) : 1
                property real h: tapeRibbon.rows * tapeRibbon.rowH
                Layout.fillWidth: true
                Layout.preferredHeight: Math.round(tapeRibbon.h)
                visible: display.visible && !win.prog && !win.panelOpen && win.tape.length > 0 && !(win.mode === "scientific" && win.shortWin)
                clip: true
                Behavior on h { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }

                Column {
                    width: parent.width - tapeFold.width - Theme.s3
                    Repeater {
                        model: win.tape.slice(0, 3)
                        delegate: Item {
                            id: ribRow
                            required property var modelData
                            required property int index
                            width: parent ? parent.width : 0
                            height: tapeRibbon.rowH
                            readonly property string answerRaw: ribRow.modelData.raw || String(ribRow.modelData.result).replace(/,/g, "")
                            // the newest line is the brightest; the paper fades as it runs back
                            opacity: ribHov.hovered ? 1 : (ribRow.index === 0 ? 0.92 : 0.62)
                            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                            Rectangle {                       // the pointer's light on a line
                                anchors.fill: parent
                                radius: Theme.rIn
                                color: Theme.mbA(ribTap.pressed ? 0.10 : 0.05)
                                opacity: ribHov.hovered ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                            }
                            Text {
                                id: ribAnswer
                                anchors.right: parent.right; anchors.rightMargin: Theme.s3
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                text: ribRow.modelData.result
                                color: Theme.swaTextValue
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tBody
                                font.weight: Font.DemiBold
                                renderType: Theme.textCrisp
                            }
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: Theme.s3
                                anchors.right: ribAnswer.left; anchors.rightMargin: Theme.s3
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                text: (ribRow.modelData.pg ? ribRow.modelData.expr : Eng.pretty(ribRow.modelData.expr, win.group)) + " ="
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tLabel
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideLeft
                                maximumLineCount: 1
                                renderType: Theme.textCrisp
                            }
                            HoverHandler { id: ribHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: ribTap; onTapped: { win.useEntry(ribRow.modelData); padFocus.forceActiveFocus(); } }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyText(ribRow.answerRaw) }
                        }
                    }
                }
                // the fold: how many sums the tape holds, and the chevron that opens it to three lines
                Item {
                    id: tapeFold
                    anchors.right: parent.right
                    width: tapeCount.implicitWidth + 12 + 3 * Theme.s2
                    height: tapeRibbon.rowH
                    visible: win.tape.length > 1
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.rIn
                        color: Theme.mbA(foldTap.pressed ? 0.10 : 0.05)
                        opacity: foldHov.hovered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                    }
                    Text {
                        id: tapeCount
                        x: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: String(win.tape.length)
                        color: Theme.swaTextLabel
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                    NyxIcon {
                        anchors.right: parent.right; anchors.rightMargin: Theme.s2
                        anchors.verticalCenter: parent.verticalCenter
                        name: "down"; size: 12
                        visible: win.tapeMax > 1               // a window too short to unfold the tape shows the count alone
                        color: foldHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
                        rotation: win.tapeOpen ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                    }
                    HoverHandler { id: foldHov; enabled: win.tapeMax > 1; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: foldTap; enabled: win.tapeMax > 1; onTapped: { win.tapeOpen = !win.tapeOpen; padFocus.forceActiveFocus(); } }
                }
            }

            // ── programmer: the four bases, then the word size ──────────────
            // In a short window (< 620 px tall), fold the four base rows into one compact bar so the
            // programmer keypad keeps readable keys instead of collapsing to ~8 px tall.
            Item {
                id: baseBlock
                objectName: "baseBlock"
                readonly property int rowH: 24
                readonly property int binH: 40
                readonly property int compactH: Theme.instBtnH
                readonly property var activeRow: {
                    var rows = win.pgRows;
                    for (var i = 0; i < rows.length; i++) if (rows[i].b === win.pgBase) return rows[i];
                    return rows[0];
                }
                Layout.fillWidth: true
                Layout.preferredHeight: win.shortWin ? baseBlock.compactH : (3 * baseBlock.rowH + baseBlock.binH + 3 * Theme.s2)
                visible: win.prog

                Column {
                    id: baseStack
                    objectName: "baseStack"
                    anchors.fill: parent
                    spacing: Theme.s2
                    visible: !win.shortWin
                    Repeater {
                        model: win.pgRows
                        delegate: Item {
                            id: brow
                            required property var modelData
                            readonly property bool picked: brow.modelData.b === win.pgBase
                            width: baseBlock.width
                            height: brow.modelData.b === 2 ? baseBlock.binH : baseBlock.rowH
                            RoseFace {
                                asRow: true; on: brow.picked; rowLit: 0.35
                                anchors.fill: parent
                                radius: Theme.r1
                                color: brow.picked ? Theme.soften(Theme.swaWeave, 0.10) : "transparent"
                                HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.rose ? Theme.rIn : Theme.r1; hovered: browHov.hovered; pressed: browTap.pressed }
                            }
                            Rectangle {
                                visible: !Theme.rose && (brow.picked)
                                x: 0
                                y: 4
                                width: 3
                                height: parent.height - 8
                                radius: 1.5
                                color: Theme.swaWeave
                            }
                            Text {
                                x: Theme.s5
                                y: 0
                                height: parent.height
                                textFormat: Text.PlainText
                                text: brow.modelData.name
                                color: brow.picked ? Theme.swaWeaveGlow : Theme.swaTextSoft
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tLabel
                                font.weight: brow.picked ? Font.DemiBold : Font.Medium
                                font.letterSpacing: Theme.trackLabel * 0.5
                                verticalAlignment: Text.AlignVCenter
                                renderType: Theme.textCrisp
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 2 * Theme.s5 - 44
                                textFormat: Text.PlainText
                                text: brow.modelData.text
                                color: brow.picked ? Theme.swaTextValue : Theme.swaTextSoft
                                font.family: Theme.swaNum
                                font.pixelSize: brow.modelData.b === 2 ? Theme.tCaption + 1 : Theme.tLabel + 1
                                font.weight: brow.picked ? Font.DemiBold : Font.Normal
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.1
                                horizontalAlignment: Text.AlignRight
                                maximumLineCount: 2
                                elide: Text.ElideLeft
                                renderType: Theme.textCrisp
                            }
                            HoverHandler { id: browHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: browTap; onTapped: win.pgSetBase(brow.modelData.b) }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: Menu.openAtPointer(win.pgMenu(
                                    { label: qsTr("Type in ") + brow.modelData.name, action: function () { win.pgSetBase(brow.modelData.b); } }),
                                    null, brow.modelData.name, 0, 0)
                            }
                        }
                    }
                }

                RowLayout {
                    id: baseCompact
                    objectName: "baseCompact"
                    anchors.fill: parent
                    spacing: Theme.s3
                    visible: win.shortWin

                    Row {
                        id: basePills
                        objectName: "basePills"
                        spacing: Theme.s2
                        Layout.alignment: Qt.AlignVCenter
                        Repeater {
                            model: win.pgRows
                            delegate: Item {
                                id: bpill
                                objectName: "basePill_" + bpill.modelData.name
                                required property var modelData
                                readonly property bool picked: bpill.modelData.b === win.pgBase
                                width: Theme.up4(bpillText.implicitWidth + 2 * Theme.s3)
                                height: baseBlock.compactH
                                RoseFace {
                                    bare: Theme.mxBleed; SwaPlate { point: false }
                                    small: true; on: bpill.picked; hot: bpillHov.hovered; pressed: bpillTap.pressed
                                    anchors.fill: parent
                                    radius: Theme.r1
                                    color: bpill.picked ? Theme.soften(Theme.swaWeave, 0.14) : Theme.soften(Theme.swaWashDim, 0.08)
                                    border.width: win.faceBorder
                                    border.color: bpill.picked ? Theme.swaWeave : Theme.soften(Theme.swaSeamInk, bpillHov.hovered ? Theme.aFocus : Theme.aRule)
                                }
                                Loader {
                                    active: !Theme.rose; visible: active; anchors.fill: parent
                                    sourceComponent: HoverWash { radius: Theme.r1; hovered: bpillHov.hovered; pressed: bpillTap.pressed }
                                }
                                Text {
                                    id: bpillText
                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: bpill.modelData.name
                                    color: bpill.picked ? Theme.swaWeaveGlow : Theme.swaTextSoft
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                                    font.pixelSize: Theme.tLabel
                                    font.weight: bpill.picked ? Font.DemiBold : Font.Medium
                                    font.letterSpacing: Theme.trackLabel * 0.5
                                    renderType: Theme.textCrisp
                                }
                                HoverHandler { id: bpillHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: bpillTap; onTapped: win.pgSetBase(bpill.modelData.b) }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: Menu.openAtPointer(win.pgMenu(
                                        { label: qsTr("Type in ") + bpill.modelData.name, action: function () { win.pgSetBase(bpill.modelData.b); } }),
                                        null, bpill.modelData.name, 0, 0)
                                }
                            }
                        }
                    }

                    Item {
                        id: baseActiveVal
                        objectName: "baseActiveVal"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        RoseFace {
                            asRow: true; on: true; rowLit: 0.25
                            anchors.fill: parent
                            radius: Theme.r1
                            color: Theme.soften(Theme.swaWeave, 0.08)
                            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.rose ? Theme.rIn : Theme.r1; hovered: bvalHov.hovered; pressed: bvalTap.pressed }
                        }
                        Text {
                            id: baseActiveText
                            objectName: "baseActiveText"
                            anchors.left: parent.left; anchors.leftMargin: Theme.s4
                            anchors.right: parent.right; anchors.rightMargin: Theme.s4
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: baseBlock.activeRow ? baseBlock.activeRow.text.replace(/\n/g, " ") : ""
                            color: Theme.swaTextValue
                            font.family: Theme.swaNum
                            font.pixelSize: baseBlock.activeRow && baseBlock.activeRow.b === 2 ? Theme.tCaption : Theme.tLabel + 1
                            font.weight: Font.DemiBold
                            font.features: ({ "tnum": 1 })
                            horizontalAlignment: Text.AlignRight
                            maximumLineCount: 1
                            wrapMode: Text.NoWrap
                            elide: Text.ElideLeft
                            renderType: Theme.textCrisp
                        }
                        HoverHandler { id: bvalHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            id: bvalTap
                            onTapped: { if (baseBlock.activeRow) win.pgCopy(baseBlock.activeRow.b, false); }
                        }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: Menu.openAtPointer(win.pgMenu(null), null, baseBlock.activeRow ? baseBlock.activeRow.name : "", 0, 0)
                        }
                    }
                }
            }
            KeyGrid {
                id: wordRow
                Layout.fillWidth: true
                Layout.preferredHeight: 26
                visible: win.prog
                columns: 5
                gap: Theme.s3
                lit: win.flashKey
                model: [
                    { k: "w64", cap: "QWORD", role: "chip", on: win.pgWord === 64, cu: true },
                    { k: "w32", cap: "DWORD", role: "chip", on: win.pgWord === 32, cu: true },
                    { k: "w16", cap: "WORD", role: "chip", on: win.pgWord === 16, cu: true },
                    { k: "w8", cap: "BYTE", role: "chip", on: win.pgWord === 8, cu: true },
                    { k: "bits", cap: "BITS", role: "chip", on: win.pgBits, cu: true }
                ]
                onPressed: function (k) { win.press(k); padFocus.forceActiveFocus(); }
            }

            // ── memory row ──────────────────────────────────────────────────
            Item {
                id: memRow
                Layout.fillWidth: true
                Layout.preferredHeight: win.memH
                visible: win.mode !== "convert" && win.mode !== "date" && win.mode !== "graph" && !win.panelOpen && !win.prog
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
                    visible: win.mode !== "convert" && win.mode !== "date" && win.mode !== "graph" && !win.panelOpen && !win.prog

                    readonly property bool sci: win.mode === "scientific"
                    // a function key is the shell's one button height (32); in a short window it gives up height
                    // before the digit keys do (they keep at least 36)
                    readonly property int sciRowH: Math.max(24, Math.min(Theme.instBtnH,
                        Math.floor((keysArea.height - Theme.s4 - (5 * 36 + 4 * win.keyGap) - 3 * win.keyGap) / 4)))
                    readonly property int sciH: 4 * keysArea.sciRowH + 3 * win.keyGap

                    KeyGrid {
                        id: sciGrid
                        objectName: "sciGrid"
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
                        objectName: "mainGrid"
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

                // programmer keys
                Item {
                    id: progArea
                    anchors.fill: parent
                    visible: win.prog && !win.panelOpen
                    readonly property int kindH: 24
                    readonly property int bitwH: Math.max(26, Math.min(32, Math.floor((progArea.height - 6 * 30 - 8 * win.keyGap) / 2)))

                    KeyGrid {
                        id: kindGrid
                        width: parent.width
                        height: progArea.kindH
                        columns: 4
                        gap: Theme.s3
                        lit: win.flashKey
                        model: [
                            { k: "sarith", cap: qsTr("ARITH"), role: "chip", on: win.pgShift === "arith", cu: true },
                            { k: "slogic", cap: qsTr("LOGIC"), role: "chip", on: win.pgShift === "logic", cu: true },
                            { k: "srot", cap: qsTr("ROTATE"), role: "chip", on: win.pgShift === "rot", cu: true },
                            { k: "srotc", cap: qsTr("ROT+C"), role: "chip", on: win.pgShift === "rotc", cu: true }
                        ]
                        onPressed: function (k) { win.press(k); padFocus.forceActiveFocus(); }
                    }
                    KeyGrid {
                        id: bitwGrid
                        y: kindGrid.height + win.keyGap
                        width: parent.width
                        height: progArea.bitwH
                        columns: 6
                        gap: Theme.s3
                        lit: win.flashKey
                        model: [
                            { k: "AND", role: "fun", px: Theme.tLabel }, { k: "OR", role: "fun", px: Theme.tLabel },
                            { k: "XOR", role: "fun", px: Theme.tLabel }, { k: "NOT", role: "fun", px: Theme.tLabel },
                            { k: "NAND", role: "fun", px: Theme.tLabel }, { k: "NOR", role: "fun", px: Theme.tLabel }
                        ]
                        onPressed: function (k) { win.press(k); padFocus.forceActiveFocus(); }
                    }
                    KeyGrid {
                        id: progPad
                        objectName: "progPad"
                        visible: !win.pgBits
                        y: bitwGrid.y + bitwGrid.height + win.keyGap
                        width: parent.width
                        height: parent.height - y
                        columns: 5
                        lit: win.flashKey
                        model: {
                            var b = win.pgBase;
                            function dg(c, px) { var d = Pg.digitVal(c); return { k: c, dim: d >= b, px: px === undefined ? Theme.typePx(20) : px }; }
                            var rsh = win.pgShift === "rot" ? "RoR" : win.pgShift === "rotc" ? "RCR" : win.pgShift === "logic" ? ">>>" : ">>";
                            var lsh = win.pgShift === "rot" ? "RoL" : win.pgShift === "rotc" ? "RCL" : "<<";
                            return [
                                { k: "LSH", cap: lsh, role: "fun", px: Theme.tBody }, { k: "RSH", cap: rsh, role: "fun", px: Theme.tBody },
                                { k: "clr", cap: "CLR", role: "op", px: Theme.tBody }, { k: "\u232B", cap: "\u232B", role: "op", px: Theme.typePx(20) },
                                { k: "\u00F7", cap: "\u00F7", role: "op", px: Theme.typePx(20) },
                                dg("A"), { k: "(", role: "fun", px: Theme.typePx(18) }, { k: ")", role: "fun", px: Theme.typePx(18) },
                                { k: "MOD", cap: "MOD", role: "fun", px: Theme.tBody }, { k: "\u00D7", cap: "\u00D7", role: "op", px: Theme.typePx(20) },
                                dg("B"), dg("7"), dg("8"), dg("9"), { k: "\u2212", cap: "\u2212", role: "op", px: Theme.typePx(20) },
                                dg("C"), dg("4"), dg("5"), dg("6"), { k: "+", cap: "+", role: "op", px: Theme.typePx(20) },
                                dg("D"), dg("1"), dg("2"), dg("3"), { k: "\u00B1", cap: "\u00B1", role: "aux", px: Theme.typePx(20) },
                                dg("E"), dg("F"), { k: "0", span: 2, dim: false, px: Theme.typePx(20) }, { k: "=", cap: "=", role: "equals", px: Theme.typePx(20) }
                            ];
                        }
                        onPressed: function (k) { win.press(k); padFocus.forceActiveFocus(); }
                    }

                    // the bit-toggling keypad: every bit of the word, tap to flip
                    Item {
                        id: bitPad
                        visible: win.pgBits
                        y: bitwGrid.y + bitwGrid.height + win.keyGap
                        width: parent.width
                        height: parent.height - y
                        readonly property int lowH: 36
                        readonly property int labelH: 14
                        readonly property int cg: 2                       // between bits
                        readonly property int ng: 6                       // extra between nibbles
                        readonly property int cw: Math.max(10, Math.floor((bitPad.width - 15 * bitPad.cg - 3 * bitPad.ng) / 16))
                        readonly property int x0: Math.floor((bitPad.width - (16 * bitPad.cw + 15 * bitPad.cg + 3 * bitPad.ng)) / 2)
                        readonly property int rowH: Math.max(26, Math.floor((bitPad.height - bitPad.lowH - win.keyGap - 3 * win.keyGap) / 4))
                        Repeater {
                            model: 64
                            delegate: Item {
                                id: bcell
                                required property int index
                                readonly property int row: bcell.index >> 4
                                readonly property int col: bcell.index & 15
                                readonly property int bitNo: 63 - bcell.index
                                x: bitPad.x0 + bcell.col * (bitPad.cw + bitPad.cg) + Math.floor(bcell.col / 4) * bitPad.ng
                                y: bcell.row * (bitPad.rowH + win.keyGap)
                                width: bitPad.cw
                                height: bitPad.rowH
                                Text {
                                    visible: bcell.col % 4 === 0
                                    x: 0
                                    y: 0
                                    height: bitPad.labelH
                                    textFormat: Text.PlainText
                                    text: String(bcell.bitNo)
                                    color: bcell.bitNo < win.pgWord ? Theme.swaTextSoft : Theme.swaTextLabel
                                    opacity: bcell.bitNo < win.pgWord ? 1 : 0.5
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                                    font.pixelSize: Theme.tCaption
                                    verticalAlignment: Text.AlignVCenter
                                    renderType: Theme.textCrisp
                                }
                                CalcKey {
                                    y: bitPad.labelH
                                    width: parent.width
                                    height: parent.height - bitPad.labelH
                                    role: "chip"
                                    caption: String(Pg.bit(win.pgShown, bcell.bitNo))
                                    cu: true
                                    on: Pg.bit(win.pgShown, bcell.bitNo) === 1
                                    dim: bcell.bitNo >= win.pgWord
                                    onTapped: win.pgFlip(bcell.bitNo)
                                }
                            }
                        }
                        KeyGrid {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: bitPad.lowH
                            columns: 4
                            lit: win.flashKey
                            model: [
                                { k: "clr", cap: "CLR", role: "op", px: Theme.tBody }, { k: "\u232B", cap: "\u232B", role: "op", px: Theme.typePx(20) },
                                { k: "\u00B1", cap: "\u00B1", role: "aux", px: Theme.typePx(20) }, { k: "=", cap: "=", role: "equals", px: Theme.typePx(20) }
                            ]
                            onPressed: function (k) { win.press(k); padFocus.forceActiveFocus(); }
                        }
                    }
                }

                // history / memory panel
                Item {
                    id: panel
                    anchors.fill: parent
                    visible: win.mode !== "convert" && win.mode !== "date" && win.mode !== "graph" && win.panelOpen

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

                            RoseFace {
                                asWell: true; roseRadius: Theme.rPlate
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
                                border.width: win.faceBorder
                                border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                                HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: trowHov.hovered; pressed: trowTap.pressed }
                            }
                            Text {
                                x: Theme.s5
                                y: Theme.s4
                                width: parent.width - 2 * Theme.s5 - editBtn.width - Theme.s4
                                height: Theme.lhLabel
                                textFormat: Text.PlainText
                                text: (trow.modelData.pg ? trow.modelData.expr : Eng.pretty(trow.modelData.expr, win.group)) + " ="
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tLabel
                                elide: Text.ElideLeft
                                maximumLineCount: 1
                                verticalAlignment: Text.AlignVCenter
                                renderType: Theme.textCrisp
                            }
                            Text {
                                x: Theme.s5
                                y: parent.height - height - Theme.s4
                                width: parent.width - 2 * Theme.s5 - editBtn.width - Theme.s4 - (trow.modelData.pg ? tagText.implicitWidth + Theme.s3 : 0)
                                height: Theme.lhTitle - Theme.s2
                                textFormat: Text.PlainText
                                text: trow.modelData.result
                                color: Theme.swaTextValue
                                font.family: Theme.swaNum
                                font.pixelSize: Theme.tTitle
                                font.weight: Theme.swaHeroW(Font.DemiBold)
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                verticalAlignment: Text.AlignVCenter
                                renderType: Theme.textCrisp
                            }
                            Text {
                                id: tagText
                                visible: trow.modelData.pg !== null && trow.modelData.pg !== undefined
                                anchors.right: editBtn.left
                                anchors.rightMargin: Theme.s4
                                y: parent.height - height - Theme.s4 - 2
                                textFormat: Text.PlainText
                                text: trow.modelData.pg ? Pg.baseName(trow.modelData.pg.base) + " \u00B7 " + Pg.wordName(trow.modelData.pg.word) : ""
                                color: Theme.swaWeave
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tCaption
                                font.letterSpacing: Theme.trackLabel * 0.5
                                renderType: Theme.textCrisp
                            }
                            HoverHandler { id: trowHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: trowTap; onTapped: { win.useEntry(trow.modelData); padFocus.forceActiveFocus(); } }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: Menu.openAtPointer([
                                    { label: qsTr("Use the answer"), action: function () { win.useEntry(trow.modelData); } },
                                    { label: qsTr("Edit the sum"), action: function () { win.editEntry(trow.modelData); } },
                                    { label: qsTr("Copy the answer"), action: function () { win.copyText(win.entryCopyText(trow.modelData)); } },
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
                                onTapped: { win.editEntry(trow.modelData); padFocus.forceActiveFocus(); }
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
                                textFormat: Text.PlainText
                                text: win.stateUnread ? qsTr("The saved history could not be read.") : qsTr("No calculations yet")
                                color: Theme.swaTextValue
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Font.Medium
                                renderType: Theme.textCrisp
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                textFormat: Text.PlainText
                                text: win.stateUnread ? qsTr("Your next answer starts a new one.") : qsTr("Every answer lands here. Tap one to use it again.")
                                color: Theme.swaTextSoft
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
                            RoseFace {
                                asWell: true; roseRadius: Theme.rPlate
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
                                border.width: win.faceBorder
                                border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                                HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: mrowHov.hovered; pressed: mrowTap.pressed }
                            }
                            Text {
                                x: Theme.s5
                                y: Theme.s4
                                textFormat: Text.PlainText
                                text: mrow.index === 0 ? "M1  " + qsTr("TOP") : "M" + (mrow.index + 1)
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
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
                                textFormat: Text.PlainText
                                text: win.fmt(mrow.modelData)
                                color: Theme.swaTextValue
                                font.family: Theme.swaNum
                                font.pixelSize: Theme.tTitle
                                font.weight: Theme.swaHeroW(Font.DemiBold)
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
                                color: Theme.swaTextValue
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Font.Medium
                                renderType: Theme.textCrisp
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTr("MS keeps the number on screen. M+ and M\u2212 add to the top one.")
                                color: Theme.swaTextSoft
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption + 1
                                renderType: Theme.textCrisp
                            }
                        }
                    }
                }

                // date calculation (S2)
                CalcDate { id: dateMode; anchors.fill: parent; visible: win.mode === "date" }

                // graphing (S3)
                CalcGraph {
                    id: graphMode
                    anchors.fill: parent
                    visible: win.mode === "graph"
                    onChanged: win.markDirty()
                    // "Point copied" only once the copy really landed; a failure says why instead
                    onCopyRequested: function (t) {
                        Run.copy(t, function () { win.note(qsTr("Point copied")); },
                                 function (why) { win.note(qsTr("Couldn't copy — %1").arg(why)); });
                    }
                }

                // converter
                Item {
                    id: conv
                    anchors.fill: parent
                    visible: win.mode === "convert"

                    readonly property int catH: Theme.instBtnH
                    readonly property int catBlockH: 3 * catH + 2 * win.keyGap
                    readonly property bool needsFeed: win.cvCat.needsFeed === true
                    // the line about the rates (two lines after a failed update) stands between the cards and the keys. Where
                    // the window is too short for it, cards and keys give up a few pixels; it is never behind the keys (T-0255)
                    readonly property bool tight: win.cvCat.currency === true && !conv.needsFeed
                                                  && conv.height - conv.catBlockH - Theme.s4 - 2 * 72 - win.keyGap - (4 * 38 + 3 * win.keyGap) < 40
                    readonly property int cardH: conv.tight ? 66 : 72
                    readonly property int keyRowH: conv.tight ? 34 : 38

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

                                RoseFace { bare: Theme.mxBleed; SwaPlate {}
                                    roseRadius: Theme.rPlate; on: false; hot: cardHov.hovered || card.picked; pressed: cardTap.pressed
                                    anchors.fill: parent
                                    radius: Theme.r2
                                    color: card.picked ? Theme.soften(Theme.swaAccFill, Theme.aHover) : Theme.soften(Theme.swaWashInk, Theme.aFaint)
                                    border.width: win.faceBorder
                                    border.color: card.picked ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                                    Loader { active: !Theme.rose; visible: active; anchors.fill: parent
                                        sourceComponent: HoverWash { radius: Theme.r2; hovered: cardHov.hovered; pressed: cardTap.pressed } }
                                }
                                // T-0218: From and To each stand in the wine line; the one being typed into is lit
                                BoardFrame { anchors.fill: parent; lit: card.picked || cardHov.hovered; pool: false }
                                Rectangle {
                                    visible: !Theme.rose && (card.picked)
                                    x: 0
                                    y: Theme.r2
                                    width: 4
                                    height: parent.height - 2 * Theme.r2
                                    radius: 2
                                    color: Theme.swaAccInk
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
                                    textFormat: Text.PlainText
                                    text: Units.unit(win.cvCat, card.isFrom ? win.cvFrom : win.cvTo)
                                          ? Units.unit(win.cvCat, card.isFrom ? win.cvFrom : win.cvTo).name : ""
                                    color: Theme.swaTextSoft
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
                                        textFormat: Text.PlainText
                                        text: card.isFrom ? win.cvPrettyInput()
                                              : (win.cvResult === null ? "\u2014" : win.fmt(win.cvResult))
                                        color: Theme.swaTextValue
                                        font.family: Theme.swaNum
                                        font.pixelSize: Theme.typePx(26)
                                        font.weight: Theme.swaHeroW(Font.Medium)
                                        font.features: ({ "tnum": 1 })
                                        fontSizeMode: Text.HorizontalFit
                                        minimumPixelSize: Theme.tBody
                                        horizontalAlignment: Text.AlignRight
                                        renderType: Theme.textCrisp
                                    }
                                    Text {
                                        id: cardSym
                                        anchors.verticalCenter: parent.verticalCenter
                                        textFormat: Text.PlainText
                                        text: win.unitName(card.isFrom ? win.cvFrom : win.cvTo)
                                        color: Theme.swaAccInk
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum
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
                                    ].concat(win.cvCat.currency ? [{ label: qsTr("Refresh the rates"), action: function () { win.fetchRates(true); } }] : []),
                                    null, qsTr("Convert"), 0, 0)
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

                    // where the rates come from and how old they are; Refresh asks again
                    Item {
                        id: ratesBar
                        visible: unitList.barH > 0
                        y: cards.y + cards.height + Theme.s2
                        width: parent.width
                        height: 22
                        Text {
                            anchors.left: parent.left; anchors.leftMargin: Theme.s5
                            anchors.right: refreshLink.left; anchors.rightMargin: Theme.s3
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            maximumLineCount: 2
                            textFormat: Text.PlainText
                            // a failed fetch shows the helper's own sentence, with the cached copy's date under it
                            text: win.ratesState === "fetching" ? qsTr("Updating rates\u2026")
                                  : (win.ratesState.length ? win.ratesState + (win.ratesDate().length ? "\n" + qsTr("Showing rates from %1").arg(win.ratesDate()) : "")
                                  : win.ratesFrom() + "  \u00B7  " + (win.cvCat.source || qsTr("European Central Bank")))
                            color: win.ratesState.length && win.ratesState !== "fetching" ? Theme.swaWarnMi : Theme.swaTextLabel
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            renderType: Theme.textCrisp
                        }
                        Text {
                            id: refreshLink
                            anchors.right: parent.right; anchors.rightMargin: Theme.s5
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Refresh")
                            color: rlHov.hovered ? Theme.swaTextValue : Theme.swaAccInk
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.weight: Font.DemiBold
                            renderType: Theme.textCrisp
                            HoverHandler { id: rlHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: win.fetchRates(true) }
                        }
                    }

                    // every unit of the category at once
                    ListView {
                        id: unitList
                        // whole rows only, centred in the space between the cards and the keypad
                        readonly property int rowH: 28
                        readonly property int keypadH: 4 * conv.keyRowH + 3 * win.keyGap
                        readonly property int barH: win.cvCat.currency && !conv.needsFeed ? 24 : 0
                        readonly property int freeH: Math.max(0, conv.height - (cards.y + cards.height) - keypadH - 2 * Theme.s4 - barH)
                        readonly property int rows: Math.floor(unitList.freeH / unitList.rowH)      // none rather than half of one behind the keys
                        y: cards.y + cards.height + Theme.s4 + barH + Math.max(0, Math.floor((unitList.freeH - unitList.rows * unitList.rowH) / 2))
                        width: parent.width
                        height: unitList.rows * unitList.rowH
                        snapMode: ListView.SnapToItem
                        visible: !conv.needsFeed && unitList.rows > 0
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
                            SmoothRect { property color swaInk: urow.isFrom || urow.isTo ? Theme.swaFill(Theme.swaAccFill, 0.14) : "transparent"; SwaPool {}
                                anchors.fill: parent
                                radius: Theme.r1
                                color: Theme.mxBleed ? "transparent" : urow.isFrom || urow.isTo ? Theme.soften(Theme.swaAccFill, 0.14) : "transparent"
                                HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: urowHov.hovered; pressed: urowTap.pressed }
                            }
                            Rectangle {
                                visible: urow.isFrom || urow.isTo
                                x: 0
                                y: 6
                                width: 3
                                height: parent.height - 12
                                radius: 1.5
                                color: Theme.swaAccInk
                            }
                            Text {
                                x: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width * 0.5
                                textFormat: Text.PlainText
                                text: urow.modelData.name
                                color: urow.isFrom || urow.isTo ? Theme.swaTextValue : Theme.swaTextSoft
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
                                textFormat: Text.PlainText
                                text: (urow.amount === null ? "\u2014" : win.fmt(urow.amount)) + "  " + urow.modelData.sym
                                color: Theme.swaTextValue
                                font.family: Theme.swaNum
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

                        AppCap { ruled: true; width: parent.width; label: qsTr("Exchange rates") }
                        StatStrip {
                            width: parent.width
                            model: [
                                { label: qsTr("Source"), value: qsTr("ECB"), level: -1 },
                                { label: qsTr("Updated"), value: win.ratesState === "fetching" ? qsTr("Now\u2026")
                                       : (win.ratesState.length || win.ratesFailed) ? "\u2014" : qsTr("Never"), level: -1 },
                                { label: qsTr("Rates"), value: win.ratesFailed ? qsTr("Could not be read")
                                       : (win.ratesState.length && win.ratesState !== "fetching") ? "\u2014" : "0", level: -1 }
                            ]
                        }
                        Item {
                            width: parent.width
                            height: noFeedBody.implicitHeight + 2 * Theme.s5
                            RoseFace {
                                asWell: true; roseRadius: Theme.rPlate
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
                                border.width: win.faceBorder
                                border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                            }
                            Column {
                                id: noFeedBody
                                x: Theme.s6
                                y: Theme.s5
                                width: parent.width - 2 * Theme.s6
                                spacing: Theme.s4
                                Text {
                                    width: parent.width
                                    textFormat: Text.PlainText
                                    text: win.ratesState === "fetching" ? qsTr("Getting today's exchange rates\u2026")
                                          : win.ratesState.length ? qsTr("Could not get exchange rates")
                                          : win.ratesFailed ? qsTr("The saved rates could not be read") : qsTr("No exchange rates yet")
                                    wrapMode: Text.WordWrap
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: Font.DemiBold
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    width: parent.width
                                    wrapMode: Text.WordWrap
                                    textFormat: Text.PlainText
                                    text: win.ratesState.length && win.ratesState !== "fetching"
                                          ? win.ratesState + " " + qsTr("The first time, rates need a connection; after that the last copy is used offline.")
                                          : qsTr("The European Central Bank publishes daily reference rates. They are fetched once, anonymously, and kept, so Currency also works offline. Every other tab needs nothing.")
                                    color: Theme.swaTextSoft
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
                            mark: win.ratesState === "fetching" ? qsTr("Getting rates\u2026") : qsTr("Get rates now")
                            onTapped: win.fetchRates(true)
                        }
                    }
                }
            }
        }
    }

    // audit G1 (2026-12-02): Log out / Restart / Shut down — write any pending change NOW, before the
    // session-end flow asks windows to close (SessionEnd.qml, Bus.sessionEnding)
    Connections {
        target: Bus
        function onSessionEnding() { if (saveTimer.running) { saveTimer.stop(); win.writeState(); } }
    }
}
