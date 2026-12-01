pragma ComponentBehavior: Bound
// Pokémon binder — neon glass FloatingWindow. Live prices from 127.0.0.1:8787.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "./appkit"

AppWindow {
    id: win

    titleText: qsTr("Cards")
    iconName: "nyxus-cards"
    subtitleText: win.page === "hot" ? qsTr("What's hot")
                : (win.page === "catalog" ? qsTr("Search the catalog") : qsTr("The wall"))
    open: Bus.cardsOpen
    onDismissed: {
        Bus.cardsOpen = false
        win.selectedCard = null
    }
    implicitWidth: 1280
    implicitHeight: 820
    minimumSize: Qt.size(860, 560)

    property string page: "wall"
    property var totals: ({ as_owned: 0, lucky_10: 0, raw_total: 0, graded_total: 0, count: 0, raw: 0, slabs: 0, graded_missing: 0 })
    property var stats: ({ cards: 0, priced: 0, psa10: 0 })
    property var cards: []
    property var wallCards: []
    property var hot: ({ gainers: [], chase: [], wanted: [], losers: [], catalog_size: 0, gainers_ready: false })
    property var catalogHits: []
    property string query: ""
    property string filter: ""
    property var selectedCard: null
    property string toast: ""
    property string backdropUrl: ""
    property bool artPulse: false

    // Phase 10: right-click a card: open it, copy what identifies it
    function copyText(s) { Quickshell.execDetached(["wl-copy", "-n", "--", String(s)]); }
    function cardMenu(c) {
        if (!c) return;
        var id = [c.name, c.set_name, c.number ? "#" + c.number : ""].filter(function (x) { return !!x; }).join(" · ");
        var rows = [
            { label: qsTr("Open"), icon: "eye", hint: "Enter", action: function () { win.selectedCard = c; } },
            { separator: true },
            { label: qsTr("Copy name"), icon: "copy", action: function () { win.copyText(c.name || ""); } },
            { label: qsTr("Copy name, set and number"), icon: "clip", action: function () { win.copyText(id); } }
        ];
        if (c.raw_market) rows.push({ label: qsTr("Copy market price (%1)").arg(win.money(c.raw_market)), icon: "card", action: function () { win.copyText(win.money(c.raw_market)); } });
        Menu.openAtPointer(rows, null, c.name || qsTr("Card"), 0, 0);
    }

    function money(v) {
        if (v === null || v === undefined || v === "")
            return "—";
        var n = Number(v);
        if (isNaN(n))
            return "—";
        return "$" + n.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    }

    function hoverArt(url, on) {
        if (on && url) {
            win.backdropUrl = url;
            win.artPulse = true;
        } else {
            win.artPulse = false;
        }
    }

    function postJson(url, body, cb) {
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            try { cb(JSON.parse(xhr.responseText)); } catch (e) { cb({}); }
        };
        xhr.open("POST", url);
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(JSON.stringify(body || {}));
    }

    function getJson(url, cb) {
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            if (xhr.status !== 200)
                return;
            try { cb(JSON.parse(xhr.responseText)); } catch (e) {}
        };
        xhr.open("GET", url);
        xhr.send();
    }

    function applyFilter() {
        var f = win.filter;
        var src = win.cards || [];
        if (!f) {
            win.wallCards = src;
            return;
        }
        var out = [];
        for (var i = 0; i < src.length; i++) {
            var c = src[i];
            if (f === "raw" && c.graded) continue;
            if (f === "slabs" && !c.graded) continue;
            if (f === "pokemon" && c.game !== "pokemon") continue;
            if (f === "onepiece" && c.game !== "onepiece") continue;
            if (f === "baseball" && c.game !== "baseball") continue;
            if (f === "soccer" && c.game !== "soccer") continue;
            out.push(c);
        }
        win.wallCards = out;
    }

    function refreshWall() {
        win.getJson("http://127.0.0.1:8787/api/collection", function (j) {
            win.totals = j.totals || win.totals;
            win.stats = j.stats || win.stats;
            win.cards = j.cards || [];
            win.applyFilter();
        });
    }
    function refreshHot() {
        win.getJson("http://127.0.0.1:8787/api/hot", function (j) {
            win.hot = j || win.hot;
        });
    }
    function refreshCatalog() {
        var q = encodeURIComponent((win.query || "").trim());
        var url = "http://127.0.0.1:8787/api/catalog.json?q=" + q;
        win.getJson(url, function (j) {
            win.catalogHits = j.hits || [];
            if (j.stats)
                win.stats = j.stats;
        });
    }
    function boot() {
        win.refreshWall();
        win.refreshHot();
        win.refreshCatalog();
        win.postJson("http://127.0.0.1:8787/api/refresh?kind=owned", {}, function () {});
    }
    readonly property var tickerItems: {
        if (win.hot.gainers && win.hot.gainers.length)
            return win.hot.gainers;
        if (win.hot.chase && win.hot.chase.length)
            return win.hot.chase;
        if (win.hot.wanted && win.hot.wanted.length)
            return win.hot.wanted;
        return [];
    }

    onOpenChanged: if (win.open) win.boot()
    onFilterChanged: win.applyFilter()
    onPageChanged: {
        if (win.page === "catalog")
            win.refreshCatalog();
        if (win.page === "hot")
            win.refreshHot();
        if (win.page === "wall")
            win.refreshWall();
    }

    IpcHandler {
        target: "cards"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.cardsOpen = true;
            win.boot();
            return "cards";
        }
        function dismiss(): string {
            Bus.cardsOpen = false;
            return "hidden";
        }
        function closeCard(): string {
            win.selectedCard = null;
            return "wall";
        }
        function wall(): string { win.page = "wall"; return "wall"; }
        function hot(): string { win.page = "hot"; win.refreshHot(); return "hot"; }
        function catalog(): string { win.page = "catalog"; win.refreshCatalog(); return "catalog"; }
        function inspect(key: string): string {
            if (!key)
                return "";
            if (/^[0-9]+$/.test(key)) {
                var id = Number(key);
                var found = null;
                var src = win.cards || [];
                for (var i = 0; i < src.length; i++) {
                    if (Number(src[i].id) === id) {
                        found = src[i];
                        break;
                    }
                }
                win.selectedCard = found || { id: id };
            } else {
                win.selectedCard = { tcg_id: key };
            }
            Bus.cardsOpen = true;
            return key;
        }
        function search(q: string): string {
            win.page = "catalog";
            win.query = q;
            searchIn.text = q;
            win.refreshCatalog();
            return q;
        }
    }

    Timer {
        interval: 8000
        running: win.open
        repeat: true
        onTriggered: {
            win.refreshWall();
            if (win.page === "hot")
                win.refreshHot();
        }
    }
    Timer {
        id: toastClear
        interval: 2200
        onTriggered: win.toast = ""
    }

    Rectangle {
        anchors.fill: parent
        color: CardsTheme.appBackground
        radius: 8

        DynamicArtBackground {
            anchors.fill: parent
            source: {
                var c = win.selectedCard;
                if (c) {
                    var u = c.image_hires || c.image_url || c.image || c.image_large || c.image_small || "";
                    if (u)
                        return u;
                }
                return win.backdropUrl;
            }
            pulse: win.artPulse || win.selectedCard !== null
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 4
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Repeater {
                    model: [
                        { id: "wall", label: "THE WALL" },
                        { id: "hot", label: "WHAT'S HOT" },
                        { id: "catalog", label: "SEARCH" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        Layout.preferredHeight: 34
                        Layout.preferredWidth: 128
                        radius: 8
                        color: win.page === modelData.id
                               ? Qt.rgba(CardsTheme.neonCyan.r, CardsTheme.neonCyan.g, CardsTheme.neonCyan.b, 0.16)
                               : "transparent"
                        border.width: 2
                        border.color: win.page === modelData.id ? CardsTheme.neonCyan
                                    : Qt.rgba(CardsTheme.neonCyan.r, CardsTheme.neonCyan.g, CardsTheme.neonCyan.b, 0.22)
                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            text: modelData.label
                            color: win.page === modelData.id ? CardsTheme.neonCyan : CardsTheme.textMuted
                            font.pixelSize: 11
                            font.bold: true
                            font.letterSpacing: 1.1
                        }
                        TapHandler { onTapped: win.page = modelData.id }
                    }
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    Layout.preferredHeight: 28
                    Layout.preferredWidth: 88
                    radius: 8
                    color: "transparent"
                    border.width: 1
                    border.color: CardsTheme.neonAmber
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: qsTr("REFRESH")
                        color: CardsTheme.neonAmber
                        font.pixelSize: 10
                        font.bold: true
                        font.letterSpacing: 0.8
                    }
                    TapHandler {
                        onTapped: {
                            win.postJson("http://127.0.0.1:8787/api/refresh?kind=owned", {}, function () {
                                win.toast = qsTr("Refreshing live markets…");
                                toastClear.restart();
                            });
                        }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    text: (win.stats.cards || 0).toLocaleString() + " catalog"
                    color: CardsTheme.textMuted
                    font.pixelSize: 12
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 72
                    radius: CardsTheme.radius
                    color: CardsTheme.cardBackground
                    border.width: CardsTheme.borderW
                    border.color: CardsTheme.neonCyan
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 0
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("RAW OWNED")
                            color: CardsTheme.neonCyan
                            font.pixelSize: 10
                            font.letterSpacing: 1.6
                            font.bold: true
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: win.money(win.totals.raw_total)
                            color: CardsTheme.textPrimary
                            font.pixelSize: 26
                            font.bold: true
                            font.family: CardsTheme.fontMono
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("TCGPlayer market · %1 copies").arg(win.totals.count || 0)
                            color: CardsTheme.textMuted
                            font.pixelSize: 11
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 72
                    radius: CardsTheme.radius
                    color: CardsTheme.cardBackground
                    border.width: CardsTheme.borderW
                    border.color: CardsTheme.neonMagenta
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 0
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("PSA / GRADED")
                            color: CardsTheme.neonMagenta
                            font.pixelSize: 10
                            font.letterSpacing: 1.6
                            font.bold: true
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: win.money(win.totals.graded_total)
                            color: CardsTheme.textPrimary
                            font.pixelSize: 26
                            font.bold: true
                            font.family: CardsTheme.fontMono
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: (win.totals.graded_missing || 0) > 0
                                  ? qsTr("slabs locked · %1 raw still need a PSA 10").arg(win.totals.graded_missing)
                                  : qsTr("PSA 10 on raw · slabs at their real grade")
                            color: CardsTheme.textMuted
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 72
                    radius: CardsTheme.radius
                    color: CardsTheme.cardBackground
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.12)
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 0
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("BOTH TOTALS")
                            color: CardsTheme.textMuted
                            font.pixelSize: 10
                            font.letterSpacing: 1.6
                            font.bold: true
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("Raw %1").arg(win.money(win.totals.raw_total))
                            color: CardsTheme.neonCyan
                            font.pixelSize: 14
                            font.bold: true
                            font.family: CardsTheme.fontMono
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("PSA / slabs %1").arg(win.money(win.totals.graded_total))
                            color: CardsTheme.neonMagenta
                            font.pixelSize: 14
                            font.bold: true
                            font.family: CardsTheme.fontMono
                        }
                    }
                }
            }

            HotTicker {
                Layout.fillWidth: true
                visible: win.page !== "catalog"
                items: win.tickerItems
                onActivated: function (item) { win.selectedCard = item; }
            }

            Text {
                renderType: Theme.textCrisp
                visible: win.page === "wall" && (win.totals.missing || 0) > 0
                Layout.fillWidth: true
                text: qsTr("%1 copies have no raw market yet (new Mega sets, Classic 034, promos). Small dollars are the live sold price for that exact printing.").arg(win.totals.missing || 0)
                color: CardsTheme.neonAmber
                font.pixelSize: 11
                wrapMode: Text.WordWrap
            }

            RowLayout {
                Layout.fillWidth: true
                visible: win.page === "wall"
                spacing: 8
                Repeater {
                    model: [
                        { id: "", label: "ALL" },
                        { id: "raw", label: "RAW" },
                        { id: "slabs", label: "SLABS" },
                        { id: "pokemon", label: "POKÉMON" },
                        { id: "onepiece", label: "ONE PIECE" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: 92
                        radius: 8
                        color: win.filter === modelData.id
                               ? Qt.rgba(CardsTheme.neonAmber.r, CardsTheme.neonAmber.g, CardsTheme.neonAmber.b, 0.16)
                               : "transparent"
                        border.width: 1
                        border.color: win.filter === modelData.id ? CardsTheme.neonAmber
                                    : Qt.rgba(CardsTheme.textMuted.r, CardsTheme.textMuted.g, CardsTheme.textMuted.b, 0.35)
                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            text: modelData.label
                            color: win.filter === modelData.id ? CardsTheme.neonAmber : CardsTheme.textMuted
                            font.pixelSize: 10
                            font.bold: true
                            font.letterSpacing: 0.8
                        }
                        TapHandler { onTapped: win.filter = modelData.id }
                    }
                }
                Item { Layout.fillWidth: true }
            }

            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: win.page === "wall" ? 0 : (win.page === "hot" ? 1 : 2)

                GridView {
                    id: wall
                    cellWidth: 210
                    cellHeight: 360
                    clip: true
                    model: win.wallCards
                    delegate: GlowingCard {
                        id: wallTile
                        required property var modelData
                        width: 196
                        height: 346
                        onActivated: win.selectedCard = modelData
                        // Phase 10: the card's own menu
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.cardMenu(wallTile.modelData) }
                        onHoveredChanged: win.hoverArt(modelData.image_url || modelData.image_hires || "", hovered)
                        chase: !!(modelData.printing && String(modelData.printing).indexOf("Illustration") >= 0)
                        amber: !!(modelData.graded)
                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 6
                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 180
                                Image {
                                    anchors.fill: parent
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    source: modelData.image_url || ""
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.centerIn: parent
                                    visible: !(modelData.image_url)
                                    text: qsTr("NO SCAN")
                                    color: CardsTheme.textMuted
                                    font.pixelSize: 11
                                    font.letterSpacing: 1.4
                                    font.bold: true
                                }
                                AdviceBadge {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    compact: true
                                    advice: modelData.advice || ({})
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: (modelData.name || "")
                                      + ((modelData.qty && Number(modelData.qty) > 1)
                                         ? ("  ×" + modelData.qty) : "")
                                color: CardsTheme.textPrimary
                                font.pixelSize: 13
                                font.bold: true
                                font.family: CardsTheme.fontUi
                                style: Text.Raised
                                styleColor: wallTile.lit ? Qt.rgba(CardsTheme.neonCyan.r, CardsTheme.neonCyan.g, CardsTheme.neonCyan.b, 0.5) : "transparent"
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: (modelData.set_name || "") + " · " + (modelData.number || "")
                                color: CardsTheme.textMuted
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            PriceBadge {
                                Layout.fillWidth: true
                                kind: "raw"
                                label: "RAW"
                                value: win.money(modelData.raw)
                                delta: modelData.pct_1d
                                pulse: true
                                confidence: modelData.raw_confidence || ""
                                sampleCount: modelData.raw_sample_count
                                note: modelData.raw_note || ""
                            }
                            PriceBadge {
                                Layout.fillWidth: true
                                kind: "graded"
                                label: modelData.graded ? (modelData.graded_label || "SLAB") : "PSA 10"
                                value: win.money(modelData.graded_price)
                                delta: null
                                confidence: modelData.psa10_confidence || (modelData.liquidity_flag || "")
                                sampleCount: modelData.psa10_sample_count
                                note: modelData.graded_note || ""
                            }
                        }
                    }
                }

                Flickable {
                    contentWidth: width
                    contentHeight: hotCol.height
                    clip: true
                    ColumnLayout {
                        id: hotCol
                        width: parent.width
                        spacing: 14
                        Text {
                            renderType: Theme.textCrisp
                            text: win.hot.gainers_ready
                                  ? qsTr("Top 7-day gainers · live TCGPlayer market")
                                  : qsTr("7-day gainers need a second daily snapshot. Chase below is live market, not a guess.")
                            color: CardsTheme.textMuted
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 12
                            Repeater {
                                model: (win.hot.gainers && win.hot.gainers.length) ? win.hot.gainers : (win.hot.wanted || [])
                                delegate: GlowingCard {
                                    id: hotTile
                                    required property var modelData
                                    width: 196
                                    height: 286
                                    onActivated: win.selectedCard = modelData
                                    onHoveredChanged: win.hoverArt(modelData.image_small || modelData.image_large || "", hovered)
                                    amber: true
                                    ColumnLayout {
                                        anchors.fill: parent
                                        spacing: 6
                                        Image {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 160
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                            source: modelData.image_small || ""
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            text: modelData.name || ""
                                            color: CardsTheme.textPrimary
                                            font.bold: true
                                            font.pixelSize: 13
                                            font.family: CardsTheme.fontUi
                                            style: Text.Raised
                                            styleColor: hotTile.lit ? Qt.rgba(CardsTheme.neonAmber.r, CardsTheme.neonAmber.g, CardsTheme.neonAmber.b, 0.5) : "transparent"
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        PriceBadge {
                                            Layout.fillWidth: true
                                            kind: "raw"
                                            label: "MARKET  7d"
                                            value: win.money(modelData.raw_market)
                                            delta: modelData.pct_7d
                                            pulse: true
                                        }
                                    }
                                }
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("Chase · Illustration Rare / Special Art / Secret")
                            color: CardsTheme.neonMagenta
                            font.pixelSize: 11
                            font.letterSpacing: 1.2
                            font.bold: true
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 12
                            Repeater {
                                model: win.hot.chase || []
                                delegate: GlowingCard {
                                    id: chaseTile
                                    required property var modelData
                                    width: 196
                                    height: 286
                                    onActivated: win.selectedCard = modelData
                                    onHoveredChanged: win.hoverArt(modelData.image_small || modelData.image_large || "", hovered)
                                    chase: true
                                    ColumnLayout {
                                        anchors.fill: parent
                                        spacing: 6
                                        Image {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 160
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                            source: modelData.image_small || ""
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            text: modelData.name || ""
                                            color: CardsTheme.textPrimary
                                            font.bold: true
                                            font.pixelSize: 13
                                            font.family: CardsTheme.fontUi
                                            style: Text.Raised
                                            styleColor: chaseTile.lit ? Qt.rgba(CardsTheme.neonMagenta.r, CardsTheme.neonMagenta.g, CardsTheme.neonMagenta.b, 0.5) : "transparent"
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            text: (modelData.rarity || "") + " · " + win.money(modelData.raw_market)
                                            color: CardsTheme.neonAmber
                                            font.pixelSize: 11
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                ColumnLayout {
                    spacing: 10

                    Rectangle {
                        id: searchWrap
                        Layout.fillWidth: true
                        Layout.preferredHeight: 48
                        radius: 12
                        color: Qt.rgba(0.08, 0.11, 0.16, 0.9)
                        border.width: 2
                        border.color: searchIn.activeFocus ? CardsTheme.neonCyan
                                      : Qt.rgba(CardsTheme.neonCyan.r, CardsTheme.neonCyan.g, CardsTheme.neonCyan.b, 0.25)
                        Behavior on border.color { ColorAnimation { duration: 140 } }

                        Rectangle {
                            id: searchGlow
                            anchors.fill: parent
                            anchors.margins: -8
                            radius: 16
                            color: "transparent"
                            border.width: searchIn.activeFocus ? 8 : 0
                            border.color: Qt.rgba(CardsTheme.neonCyan.r, CardsTheme.neonCyan.g, CardsTheme.neonCyan.b, 0.28)
                            opacity: searchIn.activeFocus ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 160 } }
                            z: -1
                        }

                        TextInput {
                            renderType: Theme.textCrisp
                            id: searchIn
                            FieldMenu { target: searchIn }   // Phase 10: Cut / Copy / Paste / Select all
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            verticalAlignment: Text.AlignVCenter
                            color: CardsTheme.textPrimary
                            font.pixelSize: 16
                            clip: true
                            text: win.query
                            onTextEdited: {
                                win.query = text;
                                searchDebounce.restart();
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.left: parent.left
                            anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Search a card — raw + PSA 10")
                            color: CardsTheme.textMuted
                            visible: searchIn.text.length === 0 && !searchIn.activeFocus
                            font.pixelSize: 15
                        }
                        Timer {
                            id: searchDebounce
                            interval: 220
                            onTriggered: win.refreshCatalog()
                        }
                    }

                    Text {
                        renderType: Theme.textCrisp
                        visible: win.catalogHits.length === 0
                        text: qsTr("Type a name or set. Raw is TCGPlayer sold comps. PSA 10 shows when a verified sale exists.")
                        color: CardsTheme.textMuted
                        font.pixelSize: 12
                    }

                    GridView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        cellWidth: 210
                        cellHeight: 340
                        clip: true
                        model: win.catalogHits
                        delegate: GlowingCard {
                            id: catTile
                            required property var modelData
                            width: 196
                            height: 326
                            onActivated: win.selectedCard = modelData
                            onHoveredChanged: win.hoverArt(modelData.image_small || modelData.image_large || "", hovered)
                            chase: String(modelData.rarity || "").indexOf("Illustration") >= 0
                                   || String(modelData.rarity || "").indexOf("Secret") >= 0
                            amber: String(modelData.rarity || "").indexOf("Rare") >= 0 && !chase
                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 6
                                Item {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 160
                                    Image {
                                        anchors.fill: parent
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        source: modelData.image_small || ""
                                    }
                                    AdviceBadge {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        compact: true
                                        advice: modelData.advice || ({})
                                    }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    text: modelData.name || ""
                                    color: CardsTheme.textPrimary
                                    font.bold: true
                                    font.pixelSize: 13
                                    font.family: CardsTheme.fontUi
                                    style: Text.Raised
                                    styleColor: catTile.lit ? Qt.rgba(CardsTheme.neonCyan.r, CardsTheme.neonCyan.g, CardsTheme.neonCyan.b, 0.5) : "transparent"
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    text: (modelData.set_name || "") + " · " + (modelData.number || "")
                                    color: CardsTheme.textMuted
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                PriceBadge {
                                    Layout.fillWidth: true
                                    kind: "raw"
                                    label: "RAW"
                                    value: win.money(modelData.raw_market)
                                    delta: modelData.pct_7d
                                    pulse: true
                                    confidence: modelData.raw_confidence || ""
                                    sampleCount: modelData.raw_sample_count
                                }
                                PriceBadge {
                                    Layout.fillWidth: true
                                    kind: "graded"
                                    label: "PSA 10"
                                    value: win.money(modelData.psa10)
                                    confidence: modelData.liquidity_flag || ""
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 8
            visible: win.toast.length > 0
            z: 90
            radius: 8
            implicitWidth: toastTxt.implicitWidth + 24
            implicitHeight: 32
            color: Qt.rgba(CardsTheme.neonCyan.r, CardsTheme.neonCyan.g, CardsTheme.neonCyan.b, 0.18)
            border.width: 1
            border.color: CardsTheme.neonCyan
            Text {
                renderType: Theme.textCrisp
                id: toastTxt
                anchors.centerIn: parent
                text: win.toast
                color: CardsTheme.neonCyan
                font.pixelSize: 12
                font.bold: true
            }
        }

        CardDetailModal {
            anchors.fill: parent
            card: win.selectedCard
            onDismissed: win.selectedCard = null
            onVaulted: {
                win.refreshWall();
                win.toast = qsTr("In the vault");
                toastClear.restart();
            }
        }
    }
}
