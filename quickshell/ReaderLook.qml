pragma ComponentBehavior: Bound
// Nyxus Suxyn — READER · the "Aa" panel: how the page looks.
// For a book: page colour, typeface, size, line spacing, line length, margins, justification,
// paragraph style and layout. For a PDF: page tone, layout, zoom and rotation.
// Every change applies at once and is remembered (reader.json prefs / the document's state).
import QtQuick
import QtQuick.Layouts
import "ReaderPalette.js" as Pal

Item {
    id: lk
    property var rd: null
    property bool shown: false
    signal closed()

    readonly property bool isPdf: lk.rd ? lk.rd.isPdf : false
    readonly property var pr: lk.rd ? lk.rd.eprefs : ({})
    function set(k, v) { lk.rd.setPref(k, v); }

    visible: opacity > 0
    opacity: lk.shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
    width: 344
    height: col.implicitHeight + 2 * Theme.s6

    Keys.onEscapePressed: function (ev) { lk.closed(); ev.accepted = true; }

    StartSlab {
        anchors.fill: parent
        cornerRadius: Theme.r3
        floorOn: true
        floorAlpha: Theme.floorAlpha
        seam: true
    }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = true; } }

    ColumnLayout {
        id: col
        x: Theme.s6
        y: Theme.s6
        width: parent.width - 2 * Theme.s6
        spacing: Theme.s4

        AppCap { Layout.fillWidth: true; ruled: true; label: qsTr("Remember page colour for") }
        AppSeg {
            small: true
            options: [{ value: false, label: qsTr("Every document") }, { value: true, label: qsTr("This document") }]
            value: lk.rd ? lk.rd.lookPerDoc : false
            onSelected: function (v) { lk.rd.setLookScope(v); }
        }

        // ── books ──────────────────────────────────────────────────────────────────────────
        AppCap { Layout.fillWidth: true; ruled: true; visible: !lk.isPdf; label: qsTr("Page colour") }
        RowLayout {
            visible: !lk.isPdf
            Layout.fillWidth: true
            spacing: Theme.s4
            Repeater {
                model: Pal.themeOrder
                delegate: Item {
                    id: sw
                    required property var modelData
                    readonly property var t: Pal.themes[sw.modelData]
                    readonly property bool on: (lk.pr.theme || "paper") === sw.modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 62
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 42; height: 42; radius: 21
                        color: sw.t.bg
                        border.width: sw.on ? 2 : 1
                        border.color: Theme.mxBleed ? Theme.swaRing(sw.on ? Theme.swaIcePrime : Theme.soften(Theme.swaSeamInk, swHov.hovered ? Theme.aFocus : 0.8)) : sw.on ? Theme.swaIcePrime : Theme.soften(Theme.swaSeamInk, swHov.hovered ? Theme.aFocus : 0.8)
                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            text: "Aa"
                            color: sw.t.ink
                            font.family: Pal.fonts.serif.family
                            font.pixelSize: Theme.typePx(15)
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        textFormat: Text.PlainText
                        text: sw.t.label
                        color: sw.on ? Theme.swaTextValue : Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        renderType: Theme.textCrisp
                    }
                    HoverHandler { id: swHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: lk.set("theme", sw.modelData) }
                }
            }
        }
        AppCap { Layout.fillWidth: true; ruled: true; visible: !lk.isPdf; label: qsTr("Typeface") }
        AppSeg {
            visible: !lk.isPdf
            small: true
            options: Pal.fontOrder.map(function (k) { return { value: k, label: Pal.fonts[k].label }; })
            value: lk.pr.font || "serif"
            onSelected: function (v) { lk.set("font", v); }
        }
        Row2 {
            visible: !lk.isPdf
            label: qsTr("Size")
            SetButton { small: true; ghost: true; text: "A−"; onClicked: lk.set("size", Math.max(12, (lk.pr.size || 19) - 1)) }
            SetSlider {
                Layout.fillWidth: true
                from: 12; to: 36; snap: 1
                value: lk.pr.size || 19
                format: function (v) { return Math.round(v) + " px"; }
                onMoved: function (v) { lk.set("size", Math.round(v)); }
            }
            SetButton { small: true; ghost: true; text: "A+"; onClicked: lk.set("size", Math.min(36, (lk.pr.size || 19) + 1)) }
        }
        Row2 {
            visible: !lk.isPdf
            label: qsTr("Spacing")
            SetSlider {
                Layout.fillWidth: true
                from: 1.1; to: 2.4; snap: 0.05
                value: lk.pr.line || 1.6
                format: function (v) { return v.toFixed(2) + "×"; }
                onMoved: function (v) { lk.set("line", Math.round(v * 100) / 100); }
            }
        }
        Row2 {
            visible: !lk.isPdf
            label: qsTr("Width")
            SetSlider {
                Layout.fillWidth: true
                from: 420; to: 1100; snap: 20
                value: lk.pr.width || 680
                format: function (v) { return Math.round(v / 9.5) + " ch"; }
                onMoved: function (v) { lk.set("width", Math.round(v)); }
            }
        }
        Row2 {
            visible: !lk.isPdf
            label: qsTr("Margins")
            SetSlider {
                Layout.fillWidth: true
                from: 0.4; to: 2.5; snap: 0.1
                value: lk.pr.margin === undefined ? 1 : lk.pr.margin
                format: function (v) { return v.toFixed(1) + "×"; }
                onMoved: function (v) { lk.set("margin", Math.round(v * 10) / 10); }
            }
        }
        Row2 {
            visible: !lk.isPdf
            label: qsTr("Justify")
            Item { Layout.fillWidth: true }
            SetSwitch { checked: lk.pr.justify !== false; onToggled: function (v) { lk.set("justify", v); } }
        }
        Row2 {
            visible: !lk.isPdf
            label: qsTr("Paragraphs")
            AppSeg {
                small: true
                options: [{ value: true, label: qsTr("Spaced") }, { value: false, label: qsTr("Indented") }]
                value: lk.pr.paraSpace !== false
                onSelected: function (v) { lk.set("paraSpace", v); }
            }
        }
        AppCap { Layout.fillWidth: true; ruled: true; visible: !lk.isPdf; label: qsTr("Layout") }
        AppSeg {
            visible: !lk.isPdf
            small: true
            options: [{ value: "scroll", label: qsTr("Scroll") }, { value: "paged", label: qsTr("Pages") }, { value: "spread", label: qsTr("Two pages") }]
            value: lk.pr.layout || "scroll"
            onSelected: function (v) { lk.set("layout", v); }
        }

        // ── PDF ────────────────────────────────────────────────────────────────────────────
        AppCap { Layout.fillWidth: true; ruled: true; visible: lk.isPdf; label: qsTr("Page tone") }
        AppSeg {
            visible: lk.isPdf
            small: true
            options: [{ value: "none", label: qsTr("Normal") }, { value: "sepia", label: qsTr("Sepia") }, { value: "night", label: qsTr("Night") }]
            value: lk.rd ? lk.rd.pdfTone : "none"
            onSelected: function (v) { lk.set("pdfTone", v); }
        }
        AppCap { Layout.fillWidth: true; ruled: true; visible: lk.isPdf; label: qsTr("Layout") }
        AppSeg {
            visible: lk.isPdf
            small: true
            options: [{ value: "scroll", label: qsTr("Continuous") }, { value: "single", label: qsTr("Single page") }, { value: "spread", label: qsTr("Two pages") }]
            value: lk.rd ? lk.rd.pdfLayout : "scroll"
            onSelected: function (v) { lk.set("pdfLayout", v); }
        }
        Row2 {
            visible: lk.isPdf && lk.rd && lk.rd.pdfLayout === "spread"
            label: qsTr("Cover alone")
            Item { Layout.fillWidth: true }
            SetSwitch { checked: lk.pr.spreadCover !== false; onToggled: function (v) { lk.set("spreadCover", v); } }
        }
        AppCap { Layout.fillWidth: true; ruled: true; visible: lk.isPdf; label: qsTr("Zoom") }
        RowLayout {
            visible: lk.isPdf
            Layout.fillWidth: true
            spacing: Theme.s3
            AppSeg {
                small: true
                options: [{ value: "width", label: qsTr("Fit width") }, { value: "page", label: qsTr("Fit page") }]
                value: lk.rd ? lk.rd.zoom : "width"
                onSelected: function (v) { lk.rd.setZoom(v); }
            }
            Item { Layout.fillWidth: true }
            SetButton { small: true; ghost: true; icon: "minus"; tip: qsTr("Zoom out"); onClicked: lk.rd.zoomStep(-1) }
            Text {
                textFormat: Text.PlainText
                text: lk.rd ? Math.round(lk.rd.zoomPct) + "%" : ""
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            SetButton { small: true; ghost: true; icon: "plus"; tip: qsTr("Zoom in"); onClicked: lk.rd.zoomStep(1) }
        }
        AppCap { Layout.fillWidth: true; ruled: true; visible: lk.isPdf; label: qsTr("Rotate") }
        RowLayout {
            visible: lk.isPdf
            Layout.fillWidth: true
            spacing: Theme.s3
            SetButton { small: true; ghost: true; icon: "refresh"; text: qsTr("Left"); onClicked: lk.rd.rotate(-90) }
            SetButton { small: true; ghost: true; icon: "refresh"; text: qsTr("Right"); onClicked: lk.rd.rotate(90) }
            Item { Layout.fillWidth: true }
            Text {
                textFormat: Text.PlainText
                text: lk.rd && lk.rd.rot ? lk.rd.rot + "°" : qsTr("Upright")
                color: Theme.swaTextSoft
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
        }

        SetButton {
            Layout.alignment: Qt.AlignRight
            Layout.topMargin: Theme.s2
            small: true
            ghost: true
            icon: "refresh"
            text: qsTr("Reset to defaults")
            onClicked: lk.rd.resetLook()
        }
    }

    // a labelled row: the label on the left, its controls after it
    component Row2: RowLayout {
        id: r2
        property string label: ""
        Layout.fillWidth: true
        spacing: Theme.s3
        Text {
            Layout.preferredWidth: 78
            textFormat: Text.PlainText
            text: r2.label
            color: Theme.swaTextSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
    }
}
