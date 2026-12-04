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
//   add a language       append ONE validated line (it must appear verbatim
//                        in /usr/share/i18n/SUPPORTED) to /etc/locale.gen with
//                        `pkexec tee -a` on stdin, then `pkexec locale-gen`.
//                        Both argv-only; nothing crosses a shell. Re-read with
//                        `locale -a` before claiming it worked.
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
    property var generated: []         // normalised names, e.g. "en_US.UTF-8"
    property var enabledLines: []      // non-comment /etc/locale.gen lines
    property var supported: []         // "xx_YY.UTF-8" from SUPPORTED
    property string draftLang: ""
    property string draftFormats: ""   // "" = same as language
    property string localeNote: ""
    property string addPick: ""
    property string addFilter: ""
    property string addNote: ""

    readonly property var managedVars: ["LANG", "LC_TIME", "LC_NUMERIC", "LC_MONETARY", "LC_MEASUREMENT"]
    readonly property string curLang: String(page.sysVars.LANG || "")
    readonly property string curFormats: {
        var t = String(page.sysVars.LC_TIME || "");
        return t === "" || t === page.curLang ? "" : t;
    }
    readonly property bool localeDirty: page.draftLang !== ""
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
    readonly property string kbLayout: SettingsStore.stringValue("kb_layout", "us")
    readonly property var kbList: page.kbLayout.split(",").filter(function (x) { return x !== ""; })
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
    function writeLayouts(list) {
        var clean = list.filter(function (c) { return page.layoutOk(c); });
        if (clean.length === 0)
            return;      // never write an empty layout: you could not type
        SettingsStore.setValue("kb_layout", clean.join(","));
        activeProbe.running = true;
    }
    function moveLayout(i, d) {
        var l = page.kbList.slice();
        var j = i + d;
        if (j < 0 || j >= l.length)
            return;
        var t = l[i]; l[i] = l[j]; l[j] = t;
        page.writeLayouts(l);
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        shellLangProbe.running = true;
        localeProbe.running = true;
        activeProbe.running = true;
    }

    Component.onCompleted: {
        shellLangProbe.running = true;
        localeProbe.running = true;
        layoutProbe.running = true;
        activeProbe.running = true;
        fcitxProbe.running = true;
    }

    // ── Q-023 loc-language · the shell's own language (per person, no admin) ────
    // The shell's translation loader reads ~/.config/nyxus/locale.conf at start, so a pick here
    // moves the menus and labels at the NEXT SIGN-IN, not live. English / Spanish / French are
    // the catalogues shipped as i18n/<code>.qm; a language only appears if its catalogue exists.
    property string shellLang: ""          // what the file holds now ("" = not set -> system language)
    property string shellLangPick: ""      // chosen, not yet written
    property bool shellLangProbed: false
    property string shellLangNote: ""
    property var shellCatalogues: ["en"]
    readonly property var shellLangNames: ({ en: "English", es: "Español", fr: "Français" })
    readonly property var shellLangOptions: page.shellCatalogues.map(function (c) {
        return { value: c, label: page.shellLangNames[c] || c };
    })
    // what is in effect for the next sign-in: the file, else the system language's first two letters
    readonly property string shellLangEffective: page.shellLang !== "" ? page.shellLang
        : (String(page.curLang).split("_")[0].toLowerCase() || "en")
    Process {
        id: shellLangProbe
        running: false
        command: ["sh", "-c",
            'f="$HOME/.config/nyxus/locale.conf"; '
          + 'if [ -r "$f" ]; then v=$(grep -iE "^[[:space:]]*LANGUAGE[[:space:]]*=" "$f" | head -n1 | cut -d= -f2- | tr -d "\\"\'[:space:]" | cut -d: -f1 | cut -d. -f1 | sed "s/[^A-Za-z_]//g"); echo "c\t$v"; else echo "c\t"; fi; '
          + 'for q in "' + String(Qt.resolvedUrl("i18n")).replace(/^file:\/\//, "") + '"/*.qm; do '
          + '[ -e "$q" ] && { b=${q##*/}; echo "q\t${b%.qm}"; }; done; true']
        stdout: StdioCollector {
            onStreamFinished: {
                var cats = ["en"], cur = "", ls = String(this.text).split("\n");
                for (var i = 0; i < ls.length; ++i) {
                    var t = ls[i].indexOf("\t");
                    if (t < 0) continue;
                    var k = ls[i].slice(0, t), v = ls[i].slice(t + 1).trim();
                    if (k === "c") cur = v.split(/[_.:]/)[0].toLowerCase();
                    else if (k === "q" && /^[a-z]{2,3}$/.test(v) && v !== "en" && cats.indexOf(v) === -1) cats.push(v);
                }
                page.shellCatalogues = cats;
                page.shellLang = cur;
                page.shellLangProbed = true;
            }
        }
    }
    Process {
        id: shellLangWrite
        running: false
        property string code: ""
        property string err: ""
        // fixed script; the code is validated against the catalogue list before this runs and
        // travels as $1, never inside the script text.
        command: ["sh", "-c",
            'set -e; d="$HOME/.config/nyxus"; mkdir -p "$d"; '
          + 'printf "# NYXUS language override - applied at next sign-in\nLANGUAGE=%s\n" "$1" > "$d/locale.conf.new"; '
          + 'mv -f "$d/locale.conf.new" "$d/locale.conf"', "sh", shellLangWrite.code]
        stderr: StdioCollector { onStreamFinished: shellLangWrite.err = String(this.text) }
        onExited: function (code) {
            if (code === 0) {
                page.shellLangNote = qsTr("Saved. Menus and labels switch to %1 the next time you sign in.")
                                     .arg(page.shellLangNames[shellLangWrite.code] || shellLangWrite.code);
                shellLangProbe.running = true;
            } else {
                page.shellLangNote = qsTr("It could not be saved: %1")
                                     .arg(String(shellLangWrite.err).trim().split("\n")[0] || qsTr("exit %1").arg(code));
            }
        }
    }
    function saveShellLang(c) {
        if (page.shellCatalogues.indexOf(c) === -1 || shellLangWrite.running) return;
        page.shellLangNote = "";
        shellLangWrite.code = c;
        shellLangWrite.running = true;
    }

    // ── probes ──────────────────────────────────────────────────────────
    // Fixed script, no user data. Sections: v = localectl vars, g = locale -a,
    // e = enabled locale.gen lines, s = SUPPORTED UTF-8 names.
    Process {
        id: localeProbe
        running: false
        command: ["sh", "-c",
            'if command -v localectl >/dev/null 2>&1; then '
          + '  localectl status 2>/dev/null | sed -n "/System Locale:/,/VC Keymap:/p" '
          + '  | grep -o "[A-Z_]*=[^ ]*" | sed "s/^/v\\t/"; '
          + 'else echo "nolocalectl"; fi; '
          + 'locale -a 2>/dev/null | sed "s/^/g\\t/"; '
          + 'grep -v "^[[:space:]]*#" /etc/locale.gen 2>/dev/null | grep -v "^[[:space:]]*$" | sed "s/^/e\\t/"; '
          + 'grep -E "^[a-z]+_[A-Z]+\\.UTF-8 UTF-8$" /usr/share/i18n/SUPPORTED 2>/dev/null | cut -d" " -f1 | sed "s/^/s\\t/"']
        stdout: StdioCollector {
            onStreamFinished: {
                var vars = {}, gen = [], en = [], sup = [];
                var lines = String(this.text).split("\n");
                page.localectlHere = true;
                for (var i = 0; i < lines.length; ++i) {
                    var ln = lines[i];
                    if (ln === "nolocalectl") { page.localectlHere = false; continue; }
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
                page.sysVars = vars;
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
                    var ks = d.keyboards || [];
                    var m = "";
                    for (var i = 0; i < ks.length; ++i)
                        if (ks[i].main) { m = String(ks[i].active_keymap || ""); break; }
                    if (m === "" && ks.length > 0)
                        m = String(ks[ks.length - 1].active_keymap || "");
                    page.activeKeymap = m;
                } catch (e) {
                    page.activeKeymap = "";
                }
            }
        }
        onExited: function (code) { page.activeFailed = code !== 0; }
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
            page.localeNote = code === 0
                ? qsTr("Saved. Sign out and back in for apps to use it.")
                : page.exitNote(code, setLocale.err, qsTr("Could not change the system language (error %1).").arg(code));
            localeProbe.running = true;     // show what localed now reports
        }
    }

    function applyLocale() {
        if (!page.localeDirty || setLocale.running || page.draftLang === "")
            return;
        if (page.generated.indexOf(page.draftLang) === -1
            || (page.draftFormats !== "" && page.generated.indexOf(page.draftFormats) === -1)) {
            page.localeNote = qsTr("That language has not been added to this computer yet.");
            return;
        }
        var args = ["timeout", "-k", "5", "60", "localectl", "set-locale", "LANG=" + page.draftLang];
        if (page.draftFormats !== "")
            for (var v of ["LC_TIME", "LC_NUMERIC", "LC_MONETARY", "LC_MEASUREMENT"])
                args.push(v + "=" + page.draftFormats);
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

    // Step 1 of adding a language: append the SUPPORTED line to locale.gen.
    // A leading newline guards against a file without a trailing one (an
    // extra blank line is harmless; a glued line would break the existing
    // locale). Skipped when the line is already enabled.
    Process {
        id: genAppend
        running: false
        property string line: ""
        property string err: ""
        stdinEnabled: true
        command: ["env", page.rootPath, "timeout", "-k", "5", "60",
                  "/usr/bin/pkexec", "tee", "-a", "/etc/locale.gen"]
        onStarted: {
            genAppend.write("\n" + genAppend.line + "\n");
            genAppend.stdinEnabled = false;
        }
        stderr: StdioCollector { onStreamFinished: genAppend.err = String(this.text) }
        onExited: function (code) {
            genAppend.stdinEnabled = true;
            if (code !== 0) {
                page.addNote = page.exitNote(code, genAppend.err, qsTr("Could not add that language (error %1).").arg(code));
                return;
            }
            genRun.running = true;
        }
    }

    // Step 2: locale-gen. Longer bound than 60 s on purpose: it rebuilds
    // every enabled locale, and killing localedef mid-write is worse than
    // waiting. Still bounded, so a never-answered prompt cannot hang it.
    Process {
        id: genRun
        running: false
        property string err: ""
        command: ["env", page.rootPath, "timeout", "-k", "5", "300", "/usr/bin/pkexec", "locale-gen"]
        stderr: StdioCollector { onStreamFinished: genRun.err = String(this.text) }
        onExited: function (code) {
            page.addNote = code === 0
                ? qsTr("Added %1. Pick it under Language or Formats.").arg(page.addPick)
                : page.exitNote(code, genRun.err, qsTr("Adding the language did not finish (error %1).").arg(code));
            localeProbe.running = true;
        }
    }
    readonly property bool genBusy: genAppend.running || genRun.running

    function addLanguage() {
        var n = page.addPick;
        if (n === "" || page.genBusy)
            return;
        if (page.supported.indexOf(n) === -1) {
            page.addNote = qsTr("%1 is not a language this system supports.").arg(n);
            return;
        }
        var line = n + " UTF-8";
        page.addNote = "";
        genAppend.err = "";
        genRun.err = "";
        if (page.enabledLines.indexOf(line) !== -1)
            genRun.running = true;          // already enabled, just not generated
        else {
            genAppend.line = line;
            genAppend.running = true;
        }
    }

    // Backstop if `timeout` itself is missing or stuck.
    Timer {
        interval: 75000
        running: setLocale.running || genAppend.running
        onTriggered: {
            if (setLocale.running) { setLocale.running = false; page.localeNote = page.exitNote(124, "", ""); }
            if (genAppend.running) { genAppend.running = false; page.addNote = page.exitNote(124, "", ""); }
        }
    }

    // ══ OVERVIEW ═══════════════════════════════════════════════════════
    // Redesign 2026-11-28: the summary row names the language in words, with the formats and the
    // keyboard in its caption. "Not set" sat in a green (OK) chip (audit M); the only chip now is
    // "Unsaved", while a change waits to be applied.
    SetCard {
        heading: qsTr("Region")
        tone: page.tone

        SetRow {
            icon: "globe"
            minH: 70
            title: !page.localeProbed ? qsTr("Reading the system language…")
                 : page.curLang !== "" ? page.localeLabel(page.curLang)
                 : !page.localectlHere ? qsTr("Language settings are not available")
                 : qsTr("No system language is set")
            sub: (page.curFormats !== "" ? qsTr("Formats %1").arg(page.localeLabel(page.curFormats)) + " · " : "")
                 + (page.kbList.length === 1 ? qsTr("Keyboard %1").arg(page.layoutName(page.kbList[0]))
                                             : qsTr("%1 keyboard layouts").arg(page.kbList.length))
            chip: page.localeDirty ? qsTr("Unsaved") : ""
            chipTone: "warn"
        }
    }

    // ══ DISPLAY LANGUAGE (this person, no administrator needed) ═════════
    SetCard {
        heading: qsTr("Display language")
        tone: page.tone
        note: qsTr("The language of the desktop's own menus, settings and labels. It changes the next time you sign in, not straight away.")

        SetRow {
            icon: "globe"
            title: qsTr("Menus and labels")
            sub: page.shellLangNote !== "" ? page.shellLangNote
                 : (page.shellLang === "" ? qsTr("Not chosen · follows the system language, or English")
                    : qsTr("Next sign-in: %1").arg(page.shellLangNames[page.shellLang] || page.shellLang))
            available: page.shellLangProbed && page.shellCatalogues.length > 1
            unavailableReason: !page.shellLangProbed ? qsTr("Reading the installed languages")
                               : qsTr("Only English is installed")
            SetChoice {
                tone: page.tone
                segmentLimit: 0
                options: page.shellLangOptions
                value: page.shellLangEffective
                onChosen: function (v) { page.saveShellLang(String(v)); }
            }
        }

        SetRow {
            icon: "info"
            title: qsTr("Applies at your next sign-in")
            sub: qsTr("Sign out and back in to see the new language. Windows that are open keep the old one until then.")
        }
    }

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
            available: page.localectlHere && page.localeProbed && page.langOptions.length > 0
            unavailableReason: !page.localectlHere ? qsTr("Language settings need the localectl tool, which is missing")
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
            available: page.localectlHere && page.localeProbed && page.langOptions.length > 0
            unavailableReason: !page.localectlHere ? qsTr("Language settings need the localectl tool, which is missing")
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
        note: qsTr("A language has to be added before the system can use it. The system asks for your permission twice.")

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
            sub: qsTr("Asks for permission twice · then pick it under Language")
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
                        l.splice(krow.index, 1);
                        page.writeLayouts(l);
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
                    var l = page.kbList.filter(function (c) { return c !== v; });
                    page.writeLayouts([v].concat(l));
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
                        page.writeLayouts(page.kbList.concat([v]));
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

        // Q-023 inp-layouts: the key combination that cycles layouts (`kb_switch`, applied by
        // HyprApply as the XKB `grp:` option). Needs two or more layouts to mean anything.
        SetRow {
            icon: "kb"
            title: qsTr("Switch shortcut")
            sub: qsTr("Press this to move to the next layout · the bar shows which one is active")
            available: page.kbList.length > 1
            unavailableReason: qsTr("Add a second layout first")
            SetChoice {
                key: "kb_switch"
                defaultValue: ""
                tone: page.tone
                segmentLimit: 0
                options: [
                    { value: "",                 label: qsTr("None") },
                    { value: "alt_shift_toggle", label: qsTr("Alt + Shift") },
                    { value: "ctrl_shift_toggle", label: qsTr("Ctrl + Shift") },
                    { value: "alt_space_toggle", label: qsTr("Alt + Space") },
                    { value: "caps_toggle",      label: qsTr("Caps Lock") },
                    { value: "ralt_toggle",      label: qsTr("Right Alt") }
                ]
            }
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
