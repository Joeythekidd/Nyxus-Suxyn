pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Time & Language ▸ Language & region.  TRK-4300.
//
// Backends, all of them the system's own tools:
//   language / formats   `localectl status` to read, `localectl set-locale
//                        LANG=… LC_TIME=… LC_NUMERIC=… LC_MONETARY=…
//                        LC_MEASUREMENT=…` to write. localed asks through
//                        polkit itself (no pkexec needed, same as hostnamectl
//                        and timedatectl on the neighbouring pages), bounded by
//                        `timeout -k 5 60` (HardwareCaps.qml pattern).
//   which locales exist  `locale -a` (generated) + /etc/locale.gen (enabled
//                        lines). Only GENERATED locales are offered: setting
//                        LANG to one that is not generated leaves every app on
//                        the C fallback.
//   add a language       ONE elevation of the fixed-verb root helper
//                        `pkexec /usr/local/libexec/nyxus-locale-helper add NAME`
//                        (T-0035, P1-8 part B): the ROOT side checks that
//                        "NAME UTF-8" is in /usr/share/i18n/SUPPORTED, enables it
//                        in /etc/locale.gen and runs locale-gen. It used to be
//                        `pkexec tee -a /etc/locale.gen` (one password = append
//                        any text to a root file) then `pkexec locale-gen`.
//                        Re-read with `locale -a` before claiming it worked.
//   keyboard layouts     the SAME `kb_layout` key SetPageKeyboard.qml writes;
//                        HyprApply.qml already accepts a comma list (`us,de`)
//                        and applies it. Names come from xkeyboard-config's
//                        rules/base.lst and are filtered to what HyprApply's
//                        guard accepts, so nothing offered here is refused.
//   input method         fcitx5-configtool, only when it is installed.
//
// Previews use Qt's own locale data (CLDR), which can differ from glibc in
// small ways — the card says "preview", not "exactly".
// Design rulings: glacier/magma via Theme tokens only; no purple/magenta/rose.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"
    title: qsTr("Language & region")
    blurb: qsTr("The language and formats the system uses, and your keyboard layouts.")

    // ── locale state ────────────────────────────────────────────────────
    property var sysVars: ({})         // what localectl reports, KEY → value
    property bool localeProbed: false
    property bool localectlHere: true
    property bool localeFailed: false      // localectl is here but its answer did not come
    // Only a complete answer may be edited and applied: `set-locale` replaces the WHOLE set, so applying over an
    // unread one would drop every LC_* the system has.
    readonly property bool localeReadable: page.localeProbed && page.localectlHere && !page.localeFailed
    property bool genFailed: false         // `locale -a` did not answer, so what is already added is unknown
    property var generated: []         // normalised names, e.g. "en_US.UTF-8"
    property var enabledLines: []      // non-comment /etc/locale.gen lines
    property var supported: []         // "xx_YY.UTF-8" from SUPPORTED
    property string draftLang: ""
    property string draftFormats: ""   // "" = same as language
    property string localeNote: ""
    property bool localeNoteBad: false     // the note is a failure: gone when the page is shown again
    property string addPick: ""
    property string addFilter: ""
    property string addNote: ""
    property bool addNoteBad: false

    readonly property var managedVars: ["LANG", "LC_TIME", "LC_NUMERIC", "LC_MONETARY", "LC_MEASUREMENT"]
    readonly property string curLang: String(page.sysVars.LANG || "")
    readonly property string curFormats: {
        var t = String(page.sysVars.LC_TIME || "");
        return t === "" || t === page.curLang ? "" : t;
    }
    readonly property bool slotDirty: page.localeDirty        // AppSlot: a chosen language not applied yet keeps Settings built
    readonly property bool localeDirty: page.localeReadable && page.draftLang !== ""
        && (page.draftLang !== page.curLang || page.draftFormats !== page.curFormats)
    readonly property string previewName: page.draftFormats !== "" ? page.draftFormats
                                          : (page.draftLang !== "" ? page.draftLang : page.curLang)

    // "en_US.utf8" → "en_US.UTF-8"; C/POSIX dropped (not a language).
    function normLocale(n) {
        var s = String(n || "").trim();
        if (s === "" || s === "C" || s === "POSIX" || /^C\./.test(s))
            return "";
        return s.replace(/\.utf-?8/i, ".UTF-8");
    }
    function localeLabel(n) {
        var base = String(n).split(".")[0].split("@")[0];
        var l = Qt.locale(base);
        if (l.name === "C" || base.indexOf("_") < 0)
            return n;
        var lang = l.nativeLanguageName || base;
        var terr = l.nativeTerritoryName || "";
        return lang.charAt(0).toUpperCase() + lang.slice(1) + (terr !== "" ? " (" + terr + ")" : "");
    }
    readonly property var langOptions: {
        var out = [];
        for (var i = 0; i < page.generated.length; ++i)
            out.push({ value: page.generated[i], label: page.localeLabel(page.generated[i]), sub: page.generated[i] });
        return out;
    }
    readonly property var formatOptions: {
        var out = [{ value: "", label: qsTr("Same as language"), sub: "" }];
        return out.concat(page.langOptions);
    }
    readonly property var addOptions: {
        var f = page.addFilter.trim().toLowerCase();
        // The empty first entry is the "nothing picked yet" face of the menu.
        var out = [{ value: "", label: qsTr("Choose a language…"), sub: "" }];
        for (var i = 0; i < page.supported.length; ++i) {
            var n = page.supported[i];
            if (page.generated.indexOf(n) !== -1)
                continue;
            var lab = page.localeLabel(n);
            if (f !== "" && n.toLowerCase().indexOf(f) === -1 && lab.toLowerCase().indexOf(f) === -1)
                continue;
            out.push({ value: n, label: lab, sub: n });
        }
        return out;
    }
    function exitNote(code, err, fallback) {
        if (code === 124 || code === 137)
            return qsTr("No answer to the password prompt in time, so nothing was changed.");
        if (code === 126 || code === 127)
            return qsTr("Administrator permission was not granted, so nothing was changed.");
        var e = String(err || "").trim().split("\n")[0];
        return e !== "" ? e : fallback;
    }

    // ── keyboard state ──────────────────────────────────────────────────
    readonly property string kbLayout: HyprApply.kbLayout
    readonly property var kbList: page.kbLayout.split(",").filter(function (x) { return x !== ""; })
    readonly property var kbVariants: {
        var raw = HyprApply.kbVariant;
        var parts = raw !== "" ? raw.split(",") : [];
        return page.kbList.map(function (_c, i) { return i < parts.length ? parts[i] : ""; });
    }
    readonly property int kbMax: 4                     // XKB has four groups
    property var layoutNames: ({})                     // code → "English (US)"
    property var layoutCodes: []
    property string layoutPick: ""
    property string layoutFilter: ""
    property string activeKeymap: ""
    // the active keymap could not be read (hyprctl did not answer): said in the Switch layout row
    // (it was amber text floating above the first section: audit P6)
    property bool activeFailed: false
    property bool fcitxHere: false
    // HyprApply.qml's guard, mirrored so nothing offered here is refused.
    function layoutOk(c) { return /^[a-z]{2,8}$/.test(c) && c !== "custom"; }
    function layoutName(c) { return page.layoutNames[c] || c; }
    readonly property var layoutOptions: {
        var f = page.layoutFilter.trim().toLowerCase();
        var out = [{ value: "", label: qsTr("Choose a layout…"), sub: "" }];
        for (var i = 0; i < page.layoutCodes.length; ++i) {
            var c = page.layoutCodes[i];
            if (page.kbList.indexOf(c) !== -1)
                continue;
            var nm = page.layoutName(c);
            if (f !== "" && c.indexOf(f) === -1 && nm.toLowerCase().indexOf(f) === -1)
                continue;
            out.push({ value: c, label: nm, sub: c });
        }
        return out;
    }
    function writeLayouts(list, variants) {
        var clean = [], cleanVars = [];
        var pool = {};
        if (!variants) {
            for (var p = 0; p < page.kbList.length; ++p) {
                var code = page.kbList[p];
                if (!pool[code]) pool[code] = [];
                pool[code].push(page.kbVariants[p] || "");
            }
        }
        for (var i = 0; i < list.length; ++i) {
            var c = list[i];
            if (!page.layoutOk(c))
                continue;
            clean.push(c);
            if (variants)
                cleanVars.push(i < variants.length ? String(variants[i] || "") : "");
            else
                cleanVars.push(pool[c] && pool[c].length > 0 ? pool[c].shift() : "");
        }
        if (clean.length === 0)
            return;      // never write an empty layout: you could not type
        var varStr = cleanVars.some(function (v) { return v !== ""; }) ? cleanVars.join(",") : "";
        SettingsStore.setValues({ kb_layout: clean.join(","), kb_variant: varStr });
        activeProbe.running = true;
    }
    function moveLayout(i, d) {
        var l = page.kbList.slice();
        var v = page.kbVariants.slice();
        var j = i + d;
        if (j < 0 || j >= l.length)
            return;
        var t = l[i]; l[i] = l[j]; l[j] = t;
        var tv = v[i]; v[i] = v[j]; v[j] = tv;
        page.writeLayouts(l, v);
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        if (page.localeNoteBad && !setLocale.running) { page.localeNote = ""; page.localeNoteBad = false; }
        if (page.addNoteBad && !page.genBusy) { page.addNote = ""; page.addNoteBad = false; }
        page.askLocale();
        activeProbe.running = true;
        fcitxProbe.running = true;
        if (page.layoutCodes.length === 0) layoutProbe.running = true;
    }

    Component.onCompleted: {
        page.askLocale();
        layoutProbe.running = true;
        activeProbe.running = true;
        fcitxProbe.running = true;
    }

    // Asked again: until the new answer is in, no language is known. Apply sends the whole set, so an old one must not
    // stand under it, not even while localectl hangs.
    function askLocale() {
        page.localeProbed = false; page.localeFailed = false;
        page.sysVars = ({});
        page.draftLang = ""; page.draftFormats = "";
        localeProbe.fresh();
    }

    // T-0244 · an answer counts only when it was asked for since the page was shown (the rule of Firewall and Updates).
    // fresh() ends a run still under way, whose answer is not used, and asks anew. After `readLimit` the question has
    // failed, whether its tool ever ends or not. `answered` comes once per question; code 0 is a tool that ended well.
    property int readLimit: 15000
    component Reading: Process {
        id: rd
        property bool waiting: false
        property bool _again: false
        property int _code: -1
        property string _out: ""
        signal answered(int code, string text)
        function fresh() {
            rd.waiting = true;
            rd._limit.restart();
            if (rd.running) { rd._again = true; rd.running = false; }
            else rd.running = true;
        }
        property Timer _limit: Timer {
            interval: page.readLimit
            onTriggered: {
                rd.waiting = false; rd._again = false;
                if (rd.running) rd.signal(9);
                rd.answered(-2, "");
            }
        }
        stdout: StdioCollector { onStreamFinished: rd._out = String(this.text) }
        onExited: function (code, status) { rd._code = code === 0 && Number(status) !== 0 ? -1 : code; }
        onRunningChanged: {
            if (rd.running) return;
            const c = rd._code, t = rd._out;
            rd._code = -1; rd._out = "";
            if (rd._again) { rd._again = false; rd.running = true; return; }
            if (!rd.waiting) return;
            rd.waiting = false;
            rd._limit.stop();
            rd.answered(c, t);
        }
    }

    // ── probes ──────────────────────────────────────────────────────────
    // Fixed script, no user data. Sections: v = localectl vars, g = locale -a,
    // e = enabled locale.gen lines, s = SUPPORTED UTF-8 names.
    Reading {
        id: localeProbe
        running: false
        command: ["sh", "-c",
            // T-0244: localectl PRESENT BUT FAILING is its own line — before, its errors were
            // thrown away and a failing tool read as "No system language is set"
            'if command -v localectl >/dev/null 2>&1; then '
          + '  o=$(localectl status 2>/dev/null); r=$?; '
            // the answer counts only when it is whole: both headings are always there, set or not. Any other
            // text with exit 0 read as "No system language is set". `localectlok` comes after the values.
          + '  case "$r $o" in "0 "*"System Locale:"*"VC Keymap:"*) '
          + '    printf "%s\\n" "$o" | sed -n "/System Locale:/,/VC Keymap:/p" '
          + '    | grep -o "[A-Z_]*=[^ ]*" | sed "s/^/v\\t/"; echo "localectlok";; '
          + '  *) echo "localectlfail";; esac; '
          + 'else echo "nolocalectl"; fi; '
          + 'if g=$(locale -a 2>/dev/null) && [ -n "$g" ]; then printf "%s\\n" "$g" | sed "s/^/g\\t/"; else echo "localefail"; fi; '
          + 'grep -v "^[[:space:]]*#" /etc/locale.gen 2>/dev/null | grep -v "^[[:space:]]*$" | sed "s/^/e\\t/"; '
          + 'grep -E "^[a-z]+_[A-Z]+\\.UTF-8 UTF-8$" /usr/share/i18n/SUPPORTED 2>/dev/null | cut -d" " -f1 | sed "s/^/s\\t/"']
        onAnswered: function (code, text) {
            var vars = {}, gen = [], en = [], sup = [];
            var lines = (code === 0 ? text : "").split("\n");
            var here = true, whole = false, genBad = false;
            for (var i = 0; i < lines.length; ++i) {
                var ln = lines[i];
                if (ln === "nolocalectl") { here = false; continue; }
                if (ln === "localectlok") { whole = true; continue; }
                if (ln === "localefail") { genBad = true; continue; }
                var t = ln.indexOf("\t");
                if (t < 0) continue;
                var k = ln.slice(0, t), v = ln.slice(t + 1).trim();
                if (k === "v") {
                    var eq = v.indexOf("=");
                    if (eq > 0) vars[v.slice(0, eq)] = v.slice(eq + 1);
                } else if (k === "g") {
                    var n = page.normLocale(v);
                    if (n !== "" && gen.indexOf(n) === -1) gen.push(n);
                } else if (k === "e") {
                    en.push(v);
                } else if (k === "s") {
                    sup.push(v);
                }
            }
            gen.sort();
            page.localectlHere = here;
            page.localeFailed = here && !whole;      // an empty or cut answer is a failed read too
            page.genFailed = genBad || lines.length < 2;
            page.sysVars = whole ? vars : ({});
            page.generated = gen;
            page.enabledLines = en;
            page.supported = sup;
            page.localeProbed = true;
            page.draftLang = page.curLang;
            page.draftFormats = page.curFormats;
            langChoice.value = Qt.binding(function () { return page.draftLang; });
            fmtChoice.value = Qt.binding(function () { return page.draftFormats; });
        }
    }

    Process {
        id: layoutProbe
        running: false
        command: ["sh", "-c",
            'f=/usr/share/X11/xkb/rules/base.lst; [ -r "$f" ] || exit 0; '
          + 'awk \'/^! layout/{f=1;next} /^!/{f=0} f && NF>1 { c=$1; $1=""; sub(/^ +/,""); print c "\\t" $0 }\' "$f"']
        stdout: StdioCollector {
            onStreamFinished: {
                var names = {}, codes = [];
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var t = lines[i].indexOf("\t");
                    if (t < 0) continue;
                    var c = lines[i].slice(0, t);
                    if (!page.layoutOk(c)) continue;
                    names[c] = lines[i].slice(t + 1);
                    codes.push(c);
                }
                codes.sort(function (a, b) { return String(names[a]).localeCompare(String(names[b])); });
                page.layoutNames = names;
                page.layoutCodes = codes;
            }
        }
    }

    // What the compositor is actually typing with right now (main keyboard).
    Process {
        id: activeProbe
        running: false
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(String(this.text));
                    var ks = d.keyboards;
                    if (!Array.isArray(ks)) throw new Error("no keyboard list");
                    var m = "";
                    for (var i = 0; i < ks.length; ++i)
                        if (ks[i].main) { m = String(ks[i].active_keymap || ""); break; }
                    if (m === "" && ks.length > 0)
                        m = String(ks[ks.length - 1].active_keymap || "");
                    page.activeKeymap = m;
                    page.activeFailed = false;
                } catch (e) {
                    page.activeKeymap = "";
                    page.activeFailed = true;
                }
            }
        }
        onExited: function (code) { if (code !== 0) { page.activeKeymap = ""; page.activeFailed = true; } }
    }

    Process {
        id: fcitxProbe
        running: false
        command: ["sh", "-c", "command -v fcitx5-configtool >/dev/null 2>&1"]
        onExited: function (code) { page.fcitxHere = code === 0; }
    }

    Process {
        id: switchNow
        running: false
        command: ["hyprctl", "switchxkblayout", "all", "next"]
        onExited: activeProbe.running = true
    }

    // ── writes ──────────────────────────────────────────────────────────
    Process {
        id: setLocale
        running: false
        property string err: ""
        stderr: StdioCollector { onStreamFinished: setLocale.err = String(this.text) }
        onExited: function (code) {
            page.localeNoteBad = code !== 0;
            page.localeNote = code === 0
                ? qsTr("Saved. Sign out and back in for apps to use it.")
                : page.exitNote(code, setLocale.err, qsTr("Could not change the system language (error %1).").arg(code));
            page.askLocale();     // show what localed now reports
        }
    }

    function applyLocale() {
        if (!page.localeReadable || !page.localeDirty || setLocale.running || page.draftLang === "")
            return;
        if (page.generated.indexOf(page.draftLang) === -1
            || (page.draftFormats !== "" && page.generated.indexOf(page.draftFormats) === -1)) {
            page.localeNoteBad = true;
            page.localeNote = qsTr("That language has not been added to this computer yet.");
            return;
        }
        var args = ["timeout", "-k", "5", "60", "localectl", "set-locale", "LANG=" + page.draftLang];
        // Formats left alone in the menu stay exactly as they are, one by one (they need not all be the same).
        var picked = page.draftFormats !== page.curFormats;
        for (var v of ["LC_TIME", "LC_NUMERIC", "LC_MONETARY", "LC_MEASUREMENT"]) {
            var had = String(page.sysVars[v] || "");
            var want = picked || had === "" ? page.draftFormats : had === page.curLang ? "" : had;
            if (want !== "") args.push(v + "=" + want);
        }
        // set-locale replaces the whole set, so keep any other LC_* the
        // system already had (LC_PAPER, LC_COLLATE …) exactly as it was.
        for (var k in page.sysVars)
            if (page.managedVars.indexOf(k) === -1 && /^LC_[A-Z]+$/.test(k))
                args.push(k + "=" + page.sysVars[k]);
        setLocale.command = args;
        setLocale.err = "";
        page.localeNote = "";
        setLocale.running = true;
    }

    // Adding a language: ONE elevation (T-0035). The helper refuses anything not
    // in SUPPORTED, enables the line (uncommenting it, or appending it), then runs
    // locale-gen; its exit 6 means the line is in /etc/locale.gen but locale-gen
    // failed. Longer bound than 60 s on purpose: locale-gen rebuilds every
    // enabled locale, and killing localedef mid-write is worse than waiting.
    // Still bounded, so a never-answered prompt cannot hang it.
    Process {
        id: genRun
        running: false
        property string name: ""
        property string err: ""
        command: ["env", page.rootPath, "timeout", "-k", "5", "300",
                  "/usr/bin/pkexec", "/usr/local/libexec/nyxus-locale-helper", "add", genRun.name]
        stderr: StdioCollector { onStreamFinished: genRun.err = String(this.text) }
        onExited: function (code) {
            // (the three messages stay in their old source order, so the translation catalogue is unchanged)
            var notAdded = qsTr("Could not add that language (error %1).").arg(code);
            page.addNoteBad = code !== 0;
            page.addNote = code === 0
                ? qsTr("Added %1. Pick it under Language or Formats.").arg(page.addPick)
                : page.exitNote(code, genRun.err, code === 6
                    ? qsTr("Adding the language did not finish (error %1).").arg(code)
                    : notAdded);
            page.askLocale();
        }
    }
    readonly property bool genBusy: genRun.running

    function addLanguage() {
        var n = page.addPick;
        if (n === "" || page.genBusy)
            return;
        if (page.supported.indexOf(n) === -1) {
            page.addNoteBad = true;
            page.addNote = qsTr("%1 is not a language this system supports.").arg(n);
            return;
        }
        page.addNote = "";
        genRun.err = "";
        genRun.name = n;                    // enabled already or not: the helper decides, then generates
        genRun.running = true;
    }

    // Backstop if `timeout` itself is missing or stuck.
    Timer {
        interval: 75000
        running: setLocale.running
        onTriggered: {
            if (setLocale.running) { setLocale.running = false; page.localeNoteBad = true; page.localeNote = page.exitNote(124, "", ""); }
        }
    }

    // ══ OVERVIEW ═══════════════════════════════════════════════════════
    // Redesign 2026-11-28: the summary row names the language in words, with the formats and the
    // keyboard in its caption. "Not set" sat in a green (OK) chip (audit M); the only chip now is
    // "Unsaved", while a change waits to be applied.
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property bool known: page.previewName !== ""      // no language read: no example of one
            readonly property var loc: Qt.locale(String(known ? page.previewName : "en_US").split(".")[0])
            readonly property string unknownNote: page.localeFailed ? qsTr("could not be read") : ""
            art: "globe"
            title: !page.localeProbed ? qsTr("Reading the system language") : page.localeFailed ? qsTr("The system language could not be read") : page.curLang !== "" ? page.localeLabel(page.curLang) : !page.localectlHere ? qsTr("Language settings are not available") : qsTr("No system language is set")
            status: page.localeDirty ? qsTr("Not applied yet") : !page.localeProbed ? qsTr("Reading") : page.localeFailed ? qsTr("Not read") : page.curLang !== "" ? qsTr("In use") : qsTr("Not set"); statusTone: page.localeDirty ? "hot" : page.localeFailed ? "warn" : page.localeProbed && page.curLang !== "" ? "ok" : "dim"
            sub: page.localeFailed ? qsTr("Which language and formats are in use is unknown") : !page.localeReadable ? "" : page.curFormats !== "" ? qsTr("Dates, numbers and money as in %1").arg(page.localeLabel(page.curFormats)) : qsTr("Dates, numbers and money follow the language")
            reads: [
                { label: qsTr("Date"), value: known ? new Date().toLocaleDateString(loc, Locale.ShortFormat) : "", words: true, note: known ? new Date().toLocaleDateString(loc, "dddd") : unknownNote },
                { label: qsTr("Number"), value: known ? Number(1234567.89).toLocaleString(loc, "f", 2) : "", words: true, note: known ? qsTr("as it is written there") : unknownNote },
                { label: qsTr("Keyboard"), value: page.kbList.length > 0 ? page.layoutName(page.kbList[0]) : "", words: true, note: page.kbList.length > 1 ? qsTr("and %1 more").arg(page.kbList.length - 1) : qsTr("one layout") } ]
            SetButton { text: qsTr("Date & time"); icon: "clock"; onClicked: Bus.openSettings("datetime") }
            SetButton { text: qsTr("Keyboard"); icon: "kb"; onClicked: Bus.openSettings("keyboard") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Region")
            tone: page.tone

            SetRow {
                icon: "globe"
                minH: 70
                title: !page.localeProbed ? qsTr("Reading the system language…")
                     : page.localeFailed ? qsTr("The system language could not be read")
                     : page.curLang !== "" ? page.localeLabel(page.curLang)
                     : !page.localectlHere ? qsTr("Language settings are not available")
                     : qsTr("No system language is set")
                sub: (page.curFormats !== "" ? qsTr("Formats %1").arg(page.localeLabel(page.curFormats)) + " · " : "")
                     + (page.kbList.length === 1 ? qsTr("Keyboard %1").arg(page.layoutName(page.kbList[0]))
                                                 : qsTr("%1 keyboard layouts").arg(page.kbList.length))
                chip: page.localeDirty ? qsTr("Unsaved") : ""
                chipTone: "warn"
            }
        } }

    // ══ LANGUAGE AND FORMATS ═══════════════════════════════════════════
    // One control per row (audit H: "Apply" was a greyed bare button under the rows). Apply and
    // Undo are rows of their own, shown only while a change is waiting; the result of applying is
    // the Language row's caption (it was a separate "Note" row).
    SetCard {
        heading: qsTr("Language and formats")
        tone: page.tone
        note: qsTr("System-wide: menus in apps that are translated, and how dates, numbers, money and units are written. Takes effect the next time you sign in.")

        SetRow {
            icon: "globe"
            title: qsTr("Language")
            sub: page.localeNote !== "" ? page.localeNote
                 : qsTr("The language apps use for their menus")
            available: page.localeReadable && page.langOptions.length > 0
            unavailableReason: !page.localectlHere ? qsTr("Language settings need the localectl tool, which is missing")
                               : page.localeFailed ? qsTr("The system language could not be read")
                               : page.genFailed ? qsTr("The languages already added could not be read")
                               : qsTr("No languages have been added yet")
            SetChoice {
                id: langChoice
                tone: page.tone
                segmentLimit: 0
                options: page.langOptions
                value: page.draftLang
                onChosen: function (v) { page.draftLang = v; }
            }
        }

        SetRow {
            icon: "cal"
            title: qsTr("Formats")
            sub: qsTr("Dates, times, numbers, currency and units")
            available: page.localeReadable && page.langOptions.length > 0
            unavailableReason: !page.localectlHere ? qsTr("Language settings need the localectl tool, which is missing")
                               : page.localeFailed ? qsTr("The system language could not be read")
                               : page.genFailed ? qsTr("The languages already added could not be read")
                               : qsTr("No languages have been added yet")
            SetChoice {
                id: fmtChoice
                tone: page.tone
                segmentLimit: 0
                options: page.formatOptions
                value: page.draftFormats
                onChosen: function (v) { page.draftFormats = v; }
            }
        }

        // The live preview: what the chosen formats look like, before anything
        // is applied. Qt's CLDR data, not glibc's — hence "preview". The short
        // date form, so the whole line fits (the long form was cut).
        SetRow {
            icon: "eye"
            title: qsTr("Preview")
            sub: {
                var n = page.previewName.split(".")[0];
                if (n === "")
                    return qsTr("Nothing to preview yet");
                var l = Qt.locale(n);
                var now = new Date();
                var units = l.measurementSystem === Locale.MetricSystem ? qsTr("metric")
                            : (l.measurementSystem === Locale.ImperialUKSystem ? qsTr("imperial (UK)") : qsTr("US customary"));
                return now.toLocaleDateString(l, Locale.ShortFormat) + " · "
                     + now.toLocaleTimeString(l, Locale.ShortFormat) + " · "
                     + Number(1234567.89).toLocaleString(l, "f", 2) + " · "
                     + Number(1234.5).toLocaleCurrencyString(l) + " · "
                     + units;
            }
        }

        SetRow {
            icon: "check"
            title: qsTr("Apply the change")
            sub: qsTr("Asks for permission · apps use it after you sign in again")
            available: page.localeDirty || setLocale.running
            SetButton {
                text: qsTr("Apply")
                primary: true
                tone: page.tone
                busy: setLocale.running
                onClicked: page.applyLocale()
            }
        }

        SetRow {
            icon: "undo"
            title: qsTr("Keep the current language")
            sub: qsTr("Puts both menus back as they were")
            available: page.localeDirty && !setLocale.running
            SetButton {
                text: qsTr("Undo")
                tone: page.tone
                onClicked: {
                    page.draftLang = page.curLang;
                    page.draftFormats = page.curFormats;
                    langChoice.value = Qt.binding(function () { return page.draftLang; });
                    fmtChoice.value = Qt.binding(function () { return page.draftFormats; });
                }
            }
        }
    }

    // ══ MORE LANGUAGES ═════════════════════════════════════════════════
    // Three rows, one control each (audit M: a search field, a menu and an Add button shared one
    // row and the Add button sat greyed under it). The Add row appears once a language is picked.
    SetCard {
        heading: qsTr("Add a language")
        tone: page.tone
        note: qsTr("A language has to be added before the system can use it. The system asks for your permission first.")

        SetRow {
            icon: "search"
            title: qsTr("Find a language")
            sub: qsTr("Type to narrow the list below")
            available: page.supported.length > 0 && (page.addOptions.length > 1 || page.addFilter !== "")
            SetField {
                implicitWidth: 200
                placeholder: qsTr("Search")
                text: page.addFilter
                onTextChanged: page.addFilter = text
            }
        }

        SetRow {
            icon: "plus"
            title: qsTr("Language to add")
            sub: page.addNote !== "" ? page.addNote
                 : page.genFailed ? qsTr("The languages already added could not be read")
                 : page.addOptions.length <= 1 && page.addFilter === "" ? qsTr("Every supported language is already added")
                 : page.addOptions.length <= 1 ? qsTr("No language matches that search")
                 : qsTr("%1 more can be added").arg(page.addOptions.length - 1)
            available: page.supported.length > 0
            unavailableReason: qsTr("The list of supported languages is missing, so there is nothing to choose")
            SetChoice {
                tone: page.tone
                visible: page.addOptions.length > 1
                width: visible ? implicitWidth : 0
                segmentLimit: 0
                options: page.addOptions
                emptyText: qsTr("No match")
                value: page.addPick
                onChosen: function (v) { page.addPick = v; }
            }
        }

        SetRow {
            icon: "dl"
            title: qsTr("Add %1").arg(page.addPick !== "" ? page.localeLabel(page.addPick) : "")
            sub: qsTr("Asks for permission · then pick it under Language")
            available: (page.addPick !== "" && page.generated.indexOf(page.addPick) === -1) || page.genBusy
            SetButton {
                text: qsTr("Add")
                tone: page.tone
                busy: page.genBusy
                busyText: qsTr("Adding…")
                onClicked: page.addLanguage()
            }
        }
    }

    // ══ KEYBOARD LAYOUTS ═══════════════════════════════════════════════
    // Each layout is one row with one control, Remove (it had Up, Down and Remove side by side:
    // audit P11). Which layout you start with is its own row; Move up / Move down are on each
    // layout's right-click menu. Picking a layout to add adds it (it took a search field, a menu
    // and a greyed Add button in one row).
    SetCard {
        heading: qsTr("Keyboard layouts")
        tone: page.tone
        note: qsTr("The first layout is the one you start with. Changes apply straight away, and are the same setting as Layout in Keyboard. Right-click a layout to move it up or down the list.")

        Repeater {
            model: page.kbList
            delegate: SetRow {
                id: krow
                required property string modelData
                required property int index
                icon: "kb"
                title: page.layoutName(krow.modelData)
                sub: (krow.index === 0 ? qsTr("Default") : qsTr("Layout %1").arg(krow.index + 1)) + " · " + krow.modelData
                menuRows: {
                    var m = [];
                    if (krow.index > 0)
                        m.push({ label: qsTr("Move up"), action: function () { page.moveLayout(krow.index, -1); } });
                    if (krow.index < page.kbList.length - 1)
                        m.push({ label: qsTr("Move down"), action: function () { page.moveLayout(krow.index, 1); } });
                    return m;
                }

                SetButton {
                    text: qsTr("Remove")
                    icon: "x"
                    tone: page.tone
                    visible: page.kbList.length > 1
                    width: visible ? implicitWidth : 0
                    onClicked: {
                        var l = page.kbList.slice();
                        var v = page.kbVariants.slice();
                        l.splice(krow.index, 1);
                        v.splice(krow.index, 1);
                        page.writeLayouts(l, v);
                    }
                }
            }
        }

        SetRow {
            icon: "star"
            title: qsTr("Start with")
            sub: qsTr("The layout the keyboard uses when you sign in")
            available: page.kbList.length > 1
            SetChoice {
                tone: page.tone
                segmentLimit: 0
                options: page.kbList.map(function (c) { return { value: c, label: page.layoutName(c) }; })
                value: page.kbList.length > 0 ? page.kbList[0] : ""
                onChosen: function (v) {
                    var l = [], vars = [];
                    for (var i = 0; i < page.kbList.length; ++i) {
                        if (page.kbList[i] === v) { l.unshift(page.kbList[i]); vars.unshift(page.kbVariants[i]); }
                        else { l.push(page.kbList[i]); vars.push(page.kbVariants[i]); }
                    }
                    page.writeLayouts(l, vars);
                }
            }
        }

        SetRow {
            icon: "search"
            title: qsTr("Find a layout")
            sub: qsTr("Type to narrow the list below")
            available: page.layoutCodes.length > 0 && page.kbList.length < page.kbMax
            SetField {
                implicitWidth: 200
                placeholder: qsTr("Search")
                text: page.layoutFilter
                onTextChanged: page.layoutFilter = text
            }
        }

        SetRow {
            icon: "plus"
            title: qsTr("Add a layout")
            sub: page.layoutOptions.length <= 1 ? qsTr("No layout matches that search")
                 : qsTr("Up to four layouts · picking one adds it")
            available: page.layoutCodes.length > 0 && page.kbList.length < page.kbMax
            unavailableReason: qsTr("The list of keyboard layouts could not be read")
            SetChoice {
                id: layoutChoice
                tone: page.tone
                visible: page.layoutOptions.length > 1
                width: visible ? implicitWidth : 0
                segmentLimit: 0
                options: page.layoutOptions
                emptyText: qsTr("No match")
                value: page.layoutPick
                onChosen: function (v) {
                    if (v !== "" && page.kbList.length < page.kbMax && page.kbList.indexOf(v) === -1)
                        page.writeLayouts(page.kbList.concat([v]), page.kbVariants.concat([""]));
                    page.layoutPick = "";
                    layoutChoice.value = Qt.binding(function () { return page.layoutPick; });
                }
            }
        }

        SetRow {
            icon: "swap"
            title: qsTr("Switch layout")
            sub: page.activeKeymap !== "" ? qsTr("Typing with %1").arg(page.activeKeymap)
                 : page.activeFailed ? qsTr("Moves to the next layout · the current one could not be read")
                 : qsTr("Moves to the next layout in the list")
            available: page.kbList.length > 1
            SetButton {
                text: qsTr("Next layout")
                tone: page.tone
                busy: switchNow.running
                onClicked: switchNow.running = true
            }
        }

        // No settings.json key for this yet: HyprApply.qml does not apply
        // `input:kb_options`, and a key with no reader is a control that lies.
        SetRow {
            title: qsTr("Switch shortcut")
            available: false
            unavailableReason: qsTr("Not available yet · use Next layout above")
        }
    }

    // ══ INPUT METHOD ═══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Input method")
        tone: page.tone
        note: qsTr("For typing languages a keyboard layout cannot cover, such as Chinese, Japanese or Korean.")

        SetRow {
            icon: "kb"
            title: qsTr("Input method settings")
            sub: qsTr("Opens the Fcitx 5 settings")
            available: page.fcitxHere
            unavailableReason: qsTr("Needs the Fcitx 5 settings tool, which is not installed")
            SetButton {
                text: qsTr("Open")
                tone: page.tone
                onClicked: Quickshell.execDetached(["fcitx5-configtool"])
            }
        }
    }

    // the one cross-link block (Keyboard and Date & time sat under INPUT METHOD: audit L)
    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone

        SetRow {
            icon: "kb"
            title: qsTr("Keyboard")
            sub: qsTr("Repeat rate, variant and Number Lock")
            navigates: true
            onActivated: Bus.openSettings("keyboard")
        }

        SetRow {
            icon: "clock"
            title: qsTr("Date & time")
            sub: qsTr("Time zone and the bar clock")
            navigates: true
            onActivated: Bus.openSettings("datetime")
        }
    }
}
