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
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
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

    Component.onCompleted: {
        localeProbe.running = true;
        layoutProbe.running = true;
        activeProbe.running = true;
        fcitxProbe.running = true;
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
                : page.exitNote(code, setLocale.err, qsTr("Could not change the system language (exit %1).").arg(code));
            localeProbe.running = true;     // show what localed now reports
        }
    }

    function applyLocale() {
        if (!page.localeDirty || setLocale.running || page.draftLang === "")
            return;
        if (page.generated.indexOf(page.draftLang) === -1
            || (page.draftFormats !== "" && page.generated.indexOf(page.draftFormats) === -1)) {
            page.localeNote = qsTr("That language is not generated on this computer yet.");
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
        command: ["env", page.execPath, "timeout", "-k", "5", "60",
                  "pkexec", "tee", "-a", "/etc/locale.gen"]
        onStarted: {
            genAppend.write("\n" + genAppend.line + "\n");
            genAppend.stdinEnabled = false;
        }
        stderr: StdioCollector { onStreamFinished: genAppend.err = String(this.text) }
        onExited: function (code) {
            genAppend.stdinEnabled = true;
            if (code !== 0) {
                page.addNote = page.exitNote(code, genAppend.err, qsTr("Could not add it to /etc/locale.gen (exit %1).").arg(code));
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
        command: ["env", page.execPath, "timeout", "-k", "5", "300", "pkexec", "locale-gen"]
        stderr: StdioCollector { onStreamFinished: genRun.err = String(this.text) }
        onExited: function (code) {
            page.addNote = code === 0
                ? qsTr("Generated %1. Pick it under Language or Formats.").arg(page.addPick)
                : page.exitNote(code, genRun.err, qsTr("locale-gen did not finish (exit %1).").arg(code));
            localeProbe.running = true;
        }
    }
    readonly property bool genBusy: genAppend.running || genRun.running

    function addLanguage() {
        var n = page.addPick;
        if (n === "" || page.genBusy)
            return;
        if (page.supported.indexOf(n) === -1) {
            page.addNote = qsTr("%1 is not in the system's list of supported locales.").arg(n);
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

    // A text field on the build's own glass (same face as Keyboard's tester).
    component Field: Pane {
        id: fld
        property alias text: input.text
        property string hint: ""
        implicitWidth: 160
        implicitHeight: 28
        elevation: 1
        radius: Theme.r1
        fill: Theme.soften(Theme.void_, 0.50)
        focusLevel: input.activeFocus ? 1.0 : 0.0
        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: "transparent"
            border.width: 1
            border.color: input.activeFocus ? Theme.paintLayers.glacier[0]
                                            : Theme.soften(Theme.text, 0.14)
        }
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: Theme.s4
            anchors.rightMargin: Theme.s4
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tLabel
            selectByMouse: true
            clip: true
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: input.text === "" && !input.activeFocus
                text: fld.hint
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
            }
        }
    }

    // ══ LANGUAGE AND FORMATS ═══════════════════════════════════════════
    SetCard {
        heading: qsTr("Language and formats")
        tone: page.tone
        note: qsTr("System-wide: menus in apps that are translated, and how dates, numbers, money and units are written. Takes effect the next time you sign in.")

        SetRow {
            glyph: ""
            title: qsTr("Language")
            sub: page.curLang !== "" ? qsTr("Now: %1").arg(page.localeLabel(page.curLang))
                                     : qsTr("The language apps use for their menus")
            available: page.localectlHere && page.localeProbed && page.langOptions.length > 0
            unavailableReason: !page.localectlHere ? qsTr("localectl is not installed")
                               : qsTr("No generated locales were found (locale -a)")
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
            glyph: ""
            title: qsTr("Formats")
            sub: qsTr("Dates, times, numbers, currency and units")
            available: page.localectlHere && page.localeProbed && page.langOptions.length > 0
            unavailableReason: !page.localectlHere ? qsTr("localectl is not installed")
                               : qsTr("No generated locales were found (locale -a)")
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
        // is applied. Qt's CLDR data, not glibc's — hence "preview".
        SetRow {
            title: qsTr("Preview")
            sub: {
                var n = page.previewName.split(".")[0];
                if (n === "")
                    return qsTr("Nothing to preview yet");
                var l = Qt.locale(n);
                var now = new Date();
                var units = l.measurementSystem === Locale.MetricSystem ? qsTr("metric")
                            : (l.measurementSystem === Locale.ImperialUKSystem ? qsTr("imperial (UK)") : qsTr("US customary"));
                return now.toLocaleDateString(l, Locale.LongFormat) + " · "
                     + now.toLocaleTimeString(l, Locale.ShortFormat) + " · "
                     + Number(1234567.89).toLocaleString(l, "f", 2) + " · "
                     + Number(1234.5).toLocaleCurrencyString(l) + " · "
                     + units;
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s3

            SetButton {
                text: qsTr("Apply")
                primary: true
                tone: page.tone
                busy: setLocale.running
                enabled: page.localeDirty && !setLocale.running
                onClicked: page.applyLocale()
            }
            SetButton {
                text: qsTr("Undo changes")
                tone: page.tone
                visible: page.localeDirty
                onClicked: {
                    page.draftLang = page.curLang;
                    page.draftFormats = page.curFormats;
                    langChoice.value = Qt.binding(function () { return page.draftLang; });
                    fmtChoice.value = Qt.binding(function () { return page.draftFormats; });
                }
            }
        }

        SetRow {
            visible: page.localeNote !== ""
            title: qsTr("Note")
            sub: page.localeNote
        }
    }

    // ══ MORE LANGUAGES ═════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Add a language")
        tone: page.tone
        note: qsTr("A language has to be generated before the system can use it. This adds its line to /etc/locale.gen and runs locale-gen; the system asks for permission twice.")

        SetRow {
            glyph: "+"
            title: qsTr("Language to add")
            sub: page.addOptions.length <= 1 && page.addFilter === ""
                 ? qsTr("Every supported UTF-8 language is already generated")
                 : qsTr("Type to narrow the list, then pick one")
            available: page.supported.length > 0
            unavailableReason: qsTr("/usr/share/i18n/SUPPORTED is missing, so there is nothing to choose from")
            Row {
                spacing: Theme.s3
                Field { hint: qsTr("Search"); text: page.addFilter; onTextChanged: page.addFilter = text }
                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    options: page.addOptions
                    emptyText: qsTr("No match")
                    value: page.addPick
                    onChosen: function (v) { page.addPick = v; }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            visible: page.supported.length > 0

            SetButton {
                text: page.addPick !== "" ? qsTr("Generate %1").arg(page.addPick) : qsTr("Generate")
                tone: page.tone
                busy: page.genBusy
                busyText: qsTr("Generating…")
                enabled: page.addPick !== "" && !page.genBusy
                         && page.generated.indexOf(page.addPick) === -1
                onClicked: page.addLanguage()
            }
        }

        SetRow {
            visible: page.addNote !== ""
            title: qsTr("Note")
            sub: page.addNote
        }
    }

    // ══ KEYBOARD LAYOUTS ═══════════════════════════════════════════════
    SetCard {
        heading: qsTr("Keyboard layouts")
        tone: page.tone
        note: qsTr("The first layout is the one you start with. Changes apply immediately — the same setting as Keyboard ▸ Layout.")

        Repeater {
            model: page.kbList
            delegate: SetRow {
                id: krow
                required property string modelData
                required property int index
                glyph: krow.index === 0 ? "" : ""
                title: page.layoutName(krow.modelData)
                sub: (krow.index === 0 ? qsTr("Default") : qsTr("Layout %1").arg(krow.index + 1)) + " · " + krow.modelData

                RowLayout {
                    spacing: Theme.s3
                    SetButton {
                        glyph: ""
                        text: qsTr("Up")
                        tone: page.tone
                        visible: page.kbList.length > 1
                        enabled: krow.index > 0
                        onClicked: page.moveLayout(krow.index, -1)
                    }
                    SetButton {
                        glyph: ""
                        text: qsTr("Down")
                        tone: page.tone
                        visible: page.kbList.length > 1
                        enabled: krow.index < page.kbList.length - 1
                        onClicked: page.moveLayout(krow.index, 1)
                    }
                    SetButton {
                        glyph: ""
                        text: qsTr("Remove")
                        tone: page.tone
                        visible: page.kbList.length > 1
                        onClicked: {
                            var l = page.kbList.slice();
                            l.splice(krow.index, 1);
                            page.writeLayouts(l);
                        }
                    }
                }
            }
        }

        SetRow {
            glyph: "+"
            title: qsTr("Add a layout")
            sub: page.kbList.length >= page.kbMax
                 ? qsTr("Up to four layouts — remove one to add another")
                 : qsTr("Type to narrow the list, then pick one")
            available: page.layoutCodes.length > 0
            unavailableReason: qsTr("The xkeyboard-config layout list (rules/base.lst) could not be read")
            Row {
                spacing: Theme.s3
                Field { hint: qsTr("Search"); text: page.layoutFilter; onTextChanged: page.layoutFilter = text }
                SetChoice {
                    id: layoutChoice
                    tone: page.tone
                    segmentLimit: 0
                    options: page.layoutOptions
                    emptyText: qsTr("No match")
                    value: page.layoutPick
                    onChosen: function (v) { page.layoutPick = v; }
                }
                SetButton {
                    text: qsTr("Add")
                    tone: page.tone
                    enabled: page.layoutPick !== "" && page.kbList.length < page.kbMax
                             && page.kbList.indexOf(page.layoutPick) === -1
                    onClicked: {
                        page.writeLayouts(page.kbList.concat([page.layoutPick]));
                        page.layoutPick = "";
                        layoutChoice.value = Qt.binding(function () { return page.layoutPick; });
                    }
                }
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Switch layout")
            sub: page.activeKeymap !== "" ? qsTr("Typing with: %1").arg(page.activeKeymap)
                                          : qsTr("Moves to the next layout in the list")
            visible: page.kbList.length > 1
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
            visible: page.kbList.length > 1
            title: qsTr("Switch shortcut")
            available: false
            unavailableReason: qsTr("Not yet — the shell does not apply a layout-switch key. Use Next layout above.")
        }
    }

    // ══ INPUT METHOD ═══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Input method")
        tone: page.tone
        note: qsTr("For typing languages a keyboard layout cannot cover, such as Chinese, Japanese or Korean.")

        SetRow {
            glyph: ""
            title: qsTr("Input method settings")
            sub: qsTr("Opens the Fcitx 5 configuration tool")
            available: page.fcitxHere
            unavailableReason: qsTr("Fcitx 5 configuration (fcitx5-configtool) is not installed")
            SetButton {
                text: qsTr("Open")
                tone: page.tone
                onClicked: Quickshell.execDetached(["fcitx5-configtool"])
            }
        }

        SetRow {
            title: qsTr("Keyboard settings")
            sub: qsTr("Repeat rate, variant and Number Lock")
            navigates: true
            onActivated: Bus.openSettings("keyboard")
        }

        SetRow {
            title: qsTr("Date & time")
            sub: qsTr("Time zone and the bar clock")
            navigates: true
            onActivated: Bus.openSettings("datetime")
        }
    }
}
