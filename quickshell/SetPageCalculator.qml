pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Calculator.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "CalcEngine.js" as Eng

SetPage {
    id: page
    property var entry: null

    title: qsTr("Calculator")
    blurb: qsTr("Angle units, digits, number grouping, history and the window it opens on.")

    ownStage: true

    // ══ THE DISPLAY (T-0144): what the page opens on ═════════════════════════════════════════════
    // The calculator's own display. Large stands the LAST SUM really done (T-0243): the Calculator stamps every sum on
    // its tape and keeps it in calculator.json; this page only ever reads that file. The engine that formats the
    // Calculator's answers (CalcEngine.js) formats it here too, with the choices on this page, so the digits and the
    // grouping below change it at once. Under it stand two worked examples (one turns on the angle unit). With nothing
    // on the tape an example takes the large place and is called one.
    readonly property bool degrees: SettingsStore.stringValue("app_calc_angle", "Degrees") !== "Radians"
    readonly property bool group: SettingsStore.boolValue("app_calc_thousands", true)
    readonly property int digits: Math.max(2, Math.min(15, Math.round(SettingsStore.numberValue("app_calc_precision", 10))))
    readonly property bool keepsTape: SettingsStore.boolValue("app_calc_keep_history", true)
    readonly property int tapeMax: Math.round(SettingsStore.numberValue("app_calc_history_max", 100))
    function shown(v) { return Eng.format(v, { group: page.group, precision: page.digits }); }
    readonly property string bigAnswer: page.shown(Math.PI * 1000000)
    readonly property string sineAnswer: page.shown(Math.sin(page.degrees ? 30 * Math.PI / 180 : 30))

    // ── the tape, as the file has it ─────────────────────────────────────────────────────────────────────────
    // "" not read yet | "ok" | "none" (no file: the Calculator has not saved anything) | "bad" (there and unreadable).
    // A read that fails after a good one takes the sums away again: they may not be the ones on the tape any more.
    property string tapeState: ""
    property var tape: []                      // [{ expr, result, raw, at (ms), pg }] newest first
    FileView {
        id: tapeFile
        path: Quickshell.env("HOME") + "/.local/state/nyxus/calculator.json"
        blockLoading: false
        watchChanges: true
        printErrors: false
        onFileChanged: tapeFile.reload()
        onLoaded: page.readTape(tapeFile.text())
        onLoadFailed: function (error) { page.tape = []; page.tapeState = error === FileViewError.FileNotFound ? "none" : "bad"; }
    }
    onReshown: { page.nowMs = Date.now(); tapeFile.reload(); }
    function readTape(text) {
        var d = null, out = [];
        try { d = JSON.parse(String(text)); } catch (e) { d = null; }
        if (!d || d.v !== 1 || (d.tape !== undefined && !Array.isArray(d.tape))) {
            page.tape = [];
            page.tapeState = "bad";
            return;
        }
        (d.tape || []).forEach(function (x) {
            if (x && typeof x.expr === "string" && typeof x.result === "string")
                out.push({ expr: x.expr, result: x.result, raw: String(x.raw || ""), at: Number(x.at) || 0, pg: !!x.pg });
        });
        page.tape = out;
        page.tapeState = "ok";
    }
    readonly property bool hasSum: page.tapeState === "ok" && page.tape.length > 0
    // an answer the way the Calculator would write it now; one it wrote in its own notation (hex, bits) stays as it wrote it
    function answerOf(e) {
        var v = e.pg || e.raw === "" ? NaN : Number(e.raw.replace("E", "e"));
        return isFinite(v) ? page.shown(v) : e.result;
    }
    function dayOf(ms) { var d = new Date(ms); return Math.round(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000); }
    // the moment the page speaks from (T-0243): "Yesterday", "3 h ago" and the fourteen days are said against it, never against
    // the moment they were written. It moves on with each minute, so the first one of a new day too, and when the page is shown again.
    property real nowMs: Date.now()
    readonly property int dayNow: page.dayOf(page.nowMs)
    SystemClock { id: minute; precision: SystemClock.Minutes; onDateChanged: page.nowMs = Math.max(Date.now(), minute.date.getTime()) }
    function whenOf(ms) {
        if (!(ms > 0)) return "";
        var gone = page.dayNow - page.dayOf(ms), t = Qt.formatTime(new Date(ms), Prefs.timeFmt);
        return gone === 0 ? t : gone === 1 ? qsTr("Yesterday") + " " + t : Qt.formatDate(new Date(ms), "MMM d") + ", " + t;
    }
    // sums a day, the last fourteen. The tape has an end (`tapeMax`): once it is full the days before its oldest sum are
    // not known, so they are left out and never drawn as days with nothing.
    readonly property bool tapeFull: page.tape.length >= page.tapeMax
    readonly property var sumDays: {
        var out = [], now = page.dayNow, oldest = page.tape.length ? page.dayOf(page.tape[page.tape.length - 1].at) : now;
        for (var i = 13; i >= 0; i--) out.push({ n: 0, dom: new Date((now - i) * 86400000).getUTCDate(), today: i === 0, known: !page.tapeFull || now - i >= oldest });
        page.tape.forEach(function (e) { var g = now - page.dayOf(e.at); if (e.at > 0 && g >= 0 && g < 14) out[13 - g].n++; });
        return out;
    }
    readonly property int sumsToday: page.sumDays[13].n
    // the tape's list takes the height a tall window has to spare
    readonly property int tapeRows: Math.max(4, Math.min(24, Math.floor((page.height - 1154) / 56)))
    function sumsWord(n) { return n === 1 ? qsTr("1 sum") : qsTr("%1 sums").arg(n); }

    // one upright a day; a day with none is a ring on the line, a day nobody can know is left empty
    component Days: Item {
        id: days
        property var list: []
        readonly property int most: { var m = 1; days.list.forEach(function (d) { m = Math.max(m, d.n); }); return m; }
        readonly property int tall: 56
        readonly property real cell: days.width / Math.max(1, days.list.length)
        implicitHeight: days.tall + Theme.s3 + Theme.tMicro + Theme.s2
        Accessible.role: Accessible.StaticText
        SetHero.Rule { y: days.tall; width: parent.width; strength: 0.4 }
        Repeater {
            model: days.list
            delegate: Item {
                id: day
                required property var modelData
                required property int index
                x: day.index * days.cell; width: days.cell; height: days.implicitHeight
                SetHero.Bar {
                    visible: day.modelData.n > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(Theme.s3, Math.min(Theme.s6, Math.round(days.cell * 0.34)))
                    height: Math.round(Theme.s4 + (days.tall - Theme.s4 - Theme.s2) * day.modelData.n / days.most)
                    y: days.tall - height
                }
                Rectangle {
                    visible: day.modelData.n === 0 && day.modelData.known
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall - height; width: Theme.s2; height: Theme.s2; radius: width / 2
                    color: Theme.swaClear; border.width: 1; border.color: Theme.soften(Theme.swaW, 0.28)
                }
                SetHero.Tag {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall + Theme.s3
                    text: String(day.modelData.dom); on: day.modelData.today
                    opacity: day.modelData.known ? 1 : 0.4
                }
            }
        }
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Calculator")
            tone: page.tapeState === "bad" ? "warn" : "dim"
            SetHero.Plate {
                id: display
                Layout.fillWidth: true
                implicitHeight: displayCol.implicitHeight + 2 * Theme.s6
                lift: 2
                lit: stage.lit
                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("π shows as %1").arg(page.shown(Math.PI))
                ColumnLayout {
                    id: displayCol
                    x: Theme.s7
                    y: Theme.s6
                    width: parent.width - 2 * Theme.s7
                    spacing: Theme.s2
                    // the annunciators: the same marks the Calculator's own display carries
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s6
                        SetHero.Tag { text: qsTr("DEG"); on: page.degrees }
                        SetHero.Tag { text: qsTr("RAD"); on: !page.degrees }
                        SetHero.Tag { text: "1,000"; on: page.group }
                        Item { Layout.fillWidth: true }
                        SetHero.Tag { text: page.keepsTape ? qsTr("History") + " " + page.tapeMax : qsTr("History") + " " + qsTr("Off"); on: page.keepsTape }
                    }
                    // the sum, then its answer set large: the last one really done, or an example that says it is one
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.s4
                        spacing: Theme.s6
                        SetHero.Tag { text: page.hasSum ? qsTr("Last sum") : qsTr("An example"); ink: Theme.swLabel }
                        SetHero.Tag { visible: page.hasSum && text !== ""; text: page.hasSum ? page.whenOf(page.tape[0].at) : ""; font.capitalization: Font.MixedCase }
                        Text {
                            Layout.fillWidth: true
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            horizontalAlignment: Text.AlignRight
                            text: page.hasSum ? page.tape[0].expr + " =" : "\u03c0 \u00d7 " + page.shown(1000000) + " ="
                            color: Theme.swLabel
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            font.features: ({ "tnum": 1 })
                            elide: Text.ElideLeft
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignRight
                        text: page.hasSum ? page.answerOf(page.tape[0]) : page.bigAnswer
                        color: Theme.swText
                        font.family: Theme.fUiTitle
                        font.pixelSize: stage.wide ? Theme.typePx(44) : Theme.tDisplay
                        font.weight: Font.Light
                        font.features: ({ "tnum": 1 })
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Theme.tTitle
                        elide: Text.ElideRight
                    }
                    // the two examples: how any answer looks with these choices, and which way the angles count
                    Text {
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignRight
                        text: "sin 30 = " + page.sineAnswer + (page.hasSum ? "   \u00b7   \u03c0 \u00d7 " + page.shown(1000000) + " = " + page.bigAnswer : "")
                        color: Theme.swHint
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideLeft
                    }
                }
            }
            // what the tape holds, and how many sums each of the last fourteen days left on it
            RowLayout {
                visible: page.hasSum
                Layout.fillWidth: true
                spacing: Theme.s8
                SetHero.Figure {
                    Layout.alignment: Qt.AlignVCenter
                    px: Theme.typePx(40)
                    value: String(page.sumsToday)
                    caption: qsTr("sums today")
                }
                Days {
                    Layout.fillWidth: true
                    list: page.sumDays
                    Accessible.name: qsTr("Sums on the tape each day, the last 14 days. Today: %1").arg(page.sumsToday)
                }
            }
            SetHero.Tag {
                visible: !page.hasSum
                Layout.fillWidth: true
                font.capitalization: Font.MixedCase
                ink: page.tapeState === "bad" ? Theme.swText : Theme.swLabel
                text: page.tapeState === "" ? qsTr("Reading the tape…")
                    : page.tapeState === "bad" ? qsTr("The tape could not be read, so no sum of yours is shown")
                    : !page.keepsTape ? qsTr("History is off: no sum is kept")
                    : qsTr("Nothing on the tape yet. Every sum the Calculator does is kept there and shown here")
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                Flow {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    SetHero.Pill { label: qsTr("Angles"); value: page.degrees ? qsTr("a full turn is 360") : qsTr("a full turn is 2π"); go: function () { page.reveal(numbersCard); } }
                    SetHero.Pill { label: qsTr("Digits"); value: String(page.digits); go: function () { page.reveal(numbersCard); } }
                    SetHero.Pill { label: qsTr("History"); value: !page.keepsTape ? qsTr("nothing is kept") : page.tapeState === "ok" ? qsTr("%1 of %2 kept").arg(page.tape.length).arg(page.tapeMax) : qsTr("sums remembered"); go: function () { page.reveal(page.hasSum ? tapeCard : historyCard); } }
                }
                // the app itself, in its own colour
                SetHero.Mark { Layout.alignment: Qt.AlignVCenter; Layout.rightMargin: Theme.s3; icon: "nyxus-calculator"; name: qsTr("Calculator") }
                SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Open Calculator"); icon: "calc"; primary: true; onClicked: Bus.openCalculator() }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Calculator")
        icon: "calc"
        // a setting's value is a neutral chip (batch 5: "Degrees" sat in the green OK chip)
        status: SettingsStore.value("app_calc_angle", "Degrees")
        level: -1
        live: qsTr("settings")
        readouts: [
            { label: qsTr("Angle"), value: String(SettingsStore.value("app_calc_angle", "Degrees")) },
            { label: qsTr("Digits"), value: String(SettingsStore.value("app_calc_precision", 10)) },
            { label: qsTr("Grouping"), value: SettingsStore.value("app_calc_thousands", true) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Copy answer"), value: SettingsStore.value("app_calc_copy_on_equals", false) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("History"), value: SettingsStore.value("app_calc_keep_history", true) ? String(SettingsStore.value("app_calc_history_max", 100)) : qsTr("Off") },
            { label: qsTr("Opens on"), value: String(SettingsStore.value("app_calc_start_mode", "Last used")) }
        ]
    }

    SetCard {
        id: numbersCard
        heading: qsTr("Numbers")
        tone: page.tone
        SetRow {
            icon: "calc"
            title: qsTr("Angle units")
            sub: qsTr("Used for sine, cosine and tangent")
            SetChoice {
                key: "app_calc_angle"
                defaultValue: "Degrees"
                options: ["Degrees", "Radians"]
            }
        }
        SetRow {
            icon: "calc"
            title: qsTr("Group thousands")
            sub: qsTr("Show 1,000,000 instead of 1000000")
            SetSwitch { key: "app_calc_thousands"; defaultValue: true }
        }
        SetRow {
            icon: "calc"
            title: qsTr("Digits shown")
            sub: qsTr("How many digits an answer keeps")
            SetSlider {
                key: "app_calc_precision"
                defaultValue: 10
                from: 2; to: 15; snap: 1
            }
        }
        SetRow {
            icon: "copy"
            title: qsTr("Copy the answer")
            sub: qsTr("Copies the result each time you press equals")
            SetSwitch { key: "app_calc_copy_on_equals"; defaultValue: false }
        }
    }

    SetCard {
        id: historyCard
        heading: qsTr("History and memory")
        tone: page.tone
        SetRow {
            icon: "history"
            title: qsTr("Opens on")
            sub: qsTr("The window the Calculator starts in")
            SetChoice {
                key: "app_calc_start_mode"
                defaultValue: "Last used"
                options: ["Last used", "Standard", "Scientific", "Convert", "Programmer"]
            }
        }
        SetRow {
            icon: "history"
            title: qsTr("Keep history between sessions")
            sub: qsTr("Answers stay on the tape after the window closes. Memory is always kept.")
            SetSwitch { key: "app_calc_keep_history"; defaultValue: true }
        }
        SetRow {
            icon: "list"
            title: qsTr("Answers kept on the tape")
            sub: qsTr("The oldest are dropped first")
            SetSlider {
                key: "app_calc_history_max"
                defaultValue: 100
                from: 10; to: 500; snap: 10
            }
        }
    }

    // ══ ON THE TAPE (T-0243) ═ the sums themselves, newest first: what the Calculator's own history holds
    SetCard {
        id: tapeCard
        heading: qsTr("On the tape")
        tone: page.tone
        summary: page.tapeState === "ok" ? page.sumsWord(page.tape.length) : page.tapeState === "bad" ? qsTr("Not known") : ""
        SetRow {
            visible: !page.hasSum
            icon: "history"
            title: page.tapeState === "" ? qsTr("Reading the tape…") : page.tapeState === "bad" ? qsTr("The tape could not be read")
                 : !page.keepsTape ? qsTr("Nothing is kept") : qsTr("No sums yet")
            sub: page.tapeState === "" ? "" : page.tapeState === "bad" ? qsTr("The Calculator still works; what it kept from before is not known here")
               : !page.keepsTape ? qsTr("Turn on the history below to keep the sums you do") : qsTr("The sums you do in the Calculator are listed here")
            Loader { active: page.tapeState === "bad"; visible: active; sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; onClicked: tapeFile.reload() } }
        }
        Repeater {
            model: page.hasSum ? page.tape.slice(0, page.tapeRows) : []
            delegate: SetRow {
                id: sum
                required property var modelData
                icon: "calc"
                title: page.answerOf(sum.modelData)
                sub: sum.modelData.expr
                valueText: page.whenOf(sum.modelData.at)
            }
        }
        SetRow {
            visible: page.hasSum && (page.tape.length > page.tapeRows || !page.keepsTape)
            icon: "list"
            title: !page.keepsTape ? qsTr("History is off now") : qsTr("%1 more on the tape").arg(page.tape.length - page.tapeRows)
            sub: !page.keepsTape ? qsTr("These are from before and go when the Calculator next saves") : qsTr("The Calculator's history shows them all")
            navigates: page.keepsTape
            onActivated: Bus.openCalculator()
        }
    }

    SetResetRow {
        what: qsTr("Calculator")
        keys: ["app_calc_angle", "app_calc_thousands",
               "app_calc_precision", "app_calc_copy_on_equals",
               "app_calc_start_mode", "app_calc_keep_history", "app_calc_history_max"]
    }
}
