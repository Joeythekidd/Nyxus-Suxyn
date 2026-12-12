pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    property var card: null
    property var detail: null
    property string vaultNote: ""
    signal dismissed()
    signal vaulted()
    focus: root.card !== null
    Keys.onEscapePressed: function (ev) { root.dismissed(); ev.accepted = true; }
    enabled: card !== null

    readonly property var d: (detail && detail.ok) ? detail : null

    function money(v) {
        if (v === null || v === undefined || v === "")
            return "—";
        var n = Number(v);
        if (isNaN(n))
            return "—";
        return "$" + n.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    }

    function pct(v) {
        if (v === null || v === undefined || v === "")
            return "";
        var n = Number(v);
        if (isNaN(n))
            return "";
        return (n > 0 ? "+" : "") + n.toFixed(1) + "%";
    }

    function deltaColor(v) {
        var n = Number(v || 0);
        if (n > 0.05)
            return CardsTheme.successGreen;
        if (n < -0.05)
            return CardsTheme.dangerRed;
        return CardsTheme.textMuted;
    }

    function arrow(v) {
        var n = Number(v || 0);
        if (n > 0.05)
            return "↑";
        if (n < -0.05)
            return "↓";
        return "●";
    }

    readonly property string cardName: d ? (d.name || "") : ((card && card.name) || "")
    readonly property string setName: d ? (d.set_name || "") : ((card && card.set_name) || "")
    readonly property string number: d ? (d.number || "") : ((card && card.number) || "")
    readonly property string rarity: d ? (d.rarity || "") : ((card && card.rarity) || "")
    readonly property string artist: d ? (d.artist || "") : ((card && card.artist) || "")
    readonly property string art: {
        if (d && d.image)
            return d.image;
        if (!card)
            return "";
        return card.image_hires || card.image_url || card.image_large || card.image_small || "";
    }
    readonly property var rawBox: d && d.raw ? d.raw : ({
        market: card ? (card.raw !== undefined ? card.raw : card.raw_market) : null,
        pct_1d: card ? card.pct_1d : null,
        pct_7d: card ? card.pct_7d : null,
        pct_30d: card ? card.pct_30d : null,
        confidence: card ? card.raw_confidence : "",
        sample_count: card ? card.raw_sample_count : null,
        liquidity: ""
    })
    readonly property var slabs: d && d.slabs ? d.slabs : ({})
    readonly property var hot: d && d.hot ? d.hot : ({ hot: false })
    readonly property var history: d && d.history ? d.history : []
    readonly property var owned: {
        if (d && d.owned)
            return d.owned;
        if (card && card.id)
            return ({ id: card.id, qty: card.qty || 1, graded: !!(card.graded) });
        return null;
    }
    readonly property string tcgId: d ? (d.tcg_id || "") : ((card && card.tcg_id) || "")
    readonly property var advice: {
        if (d && d.advice)
            return d.advice;
        if (card && card.advice)
            return card.advice;
        return ({ action: "hold", label: "HOLD (Strong Fundamentals)", reasons: [] });
    }
    readonly property string setCode: {
        if (d && d.set_code)
            return String(d.set_code);
        if (card && card.set_code)
            return String(card.set_code);
        var id = root.tcgId;
        if (id && id.indexOf("-") > 0)
            return id.split("-")[0].toUpperCase();
        return "";
    }
    readonly property string gradePill: {
        if (d && d.graded && d.graded_label)
            return String(d.graded_label);
        if (card && card.graded && card.graded_label)
            return String(card.graded_label);
        return "";
    }

    function addToVault() {
        if (!root.tcgId)
            return;
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            try {
                var j = JSON.parse(xhr.responseText);
                if (j && j.ok) {
                    root.vaultNote = j.added === "qty"
                        ? ("Vault qty now " + j.qty)
                        : "Added to vault";
                    root.vaulted();
                    root.load();
                }
            } catch (e) {}
        };
        xhr.open("POST", "http://127.0.0.1:8787/api/vault");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(JSON.stringify({ tcg_id: root.tcgId, qty: 1 }));
    }

    function load() {
        root.detail = null;
        if (!root.card)
            return;
        var url = "";
        if (root.card.id)
            url = "http://127.0.0.1:8787/api/card/" + root.card.id + "?live=1";
        else if (root.card.tcg_id)
            url = "http://127.0.0.1:8787/api/catalog/" + encodeURIComponent(root.card.tcg_id) + "?live=1";
        if (!url)
            return;
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            if (xhr.status !== 200)
                return;
            try {
                root.detail = JSON.parse(xhr.responseText);
            } catch (e) {}
        };
        xhr.open("GET", url);
        xhr.send();
    }

    onCardChanged: {
        root.vaultNote = "";
        root.load();
    }

    GlowingModal {
        anchors.fill: parent
        open: root.card !== null
        artSource: root.art
        onDismissed: root.dismissed()

        ColumnLayout {
            anchors.fill: parent
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    renderType: Theme.textCrisp
                    text: "CARD DETAIL"
                    color: CardsTheme.neonCyan
                    font.pixelSize: Theme.typePx(11)
                    font.letterSpacing: 2
                    font.bold: true
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    visible: root.tcgId.length > 0
                    Layout.preferredHeight: 28
                    Layout.preferredWidth: addLbl.implicitWidth + 20
                    radius: 8
                    color: Qt.rgba(CardsTheme.neonMagenta.r, CardsTheme.neonMagenta.g, CardsTheme.neonMagenta.b, 0.16)
                    border.width: 1
                    border.color: CardsTheme.neonMagenta
                    Text {
                        renderType: Theme.textCrisp
                        id: addLbl
                        anchors.centerIn: parent
                        text: root.owned ? "ADD ANOTHER" : "ADD TO VAULT"
                        color: CardsTheme.neonMagenta
                        font.pixelSize: Theme.typePx(10)
                        font.bold: true
                        font.letterSpacing: 0.8
                    }
                    TapHandler { onTapped: root.addToVault() }
                }
                Rectangle {
                    width: 28
                    height: 28
                    radius: 8
                    color: Qt.rgba(CardsTheme.neonCyan.r, CardsTheme.neonCyan.g, CardsTheme.neonCyan.b, 0.12)
                    border.width: 1
                    border.color: CardsTheme.neonCyan
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: "×"
                        color: CardsTheme.neonCyan
                        font.pixelSize: Theme.typePx(16)
                        font.bold: true
                    }
                    HoverHandler { id: closeHov }
                    KitTip { mx: Theme.mx; hovered: closeHov.hovered; text: qsTr("Close"); kbd: "Esc"; alignEnd: true }
                    TapHandler { onTapped: root.dismissed() }
                }
            }

            Rectangle {
                visible: !!(root.hot && root.hot.hot)
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                radius: 8
                color: Qt.rgba(CardsTheme.neonMagenta.r, CardsTheme.neonMagenta.g, CardsTheme.neonMagenta.b, 0.16)
                border.width: 2
                border.color: CardsTheme.neonMagenta
                opacity: 1
                SequentialAnimation on opacity {
                    running: !Prefs.reducedMotion && Bus.cardsOpen && !!(root.hot && root.hot.hot)
                    loops: Animation.Infinite
                    NumberAnimation { from: 1; to: 0.5; duration: 700 }
                    NumberAnimation { from: 0.5; to: 1; duration: 700 }
                }
                Text {
                    renderType: Theme.textCrisp
                    anchors.centerIn: parent
                    text: "🔥  " + ((root.hot && root.hot.banner) || "High Demand Chase Card – Trending Upwards")
                    color: CardsTheme.neonMagenta
                    font.pixelSize: Theme.typePx(12)
                    font.bold: true
                    font.family: CardsTheme.fontUi
                }
            }

            AdviceBadge {
                Layout.fillWidth: true
                advice: root.advice
            }

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: col.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: col
                    width: parent.width
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        Item {
                            Layout.preferredWidth: 168
                            Layout.preferredHeight: 234
                            Image {
                                id: art
                                anchors.fill: parent
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                source: root.art
                            }
                            Rectangle {
                                anchors.fill: art
                                radius: 8
                                color: "transparent"
                                border.width: 1
                                border.color: Qt.rgba(0, 0, 0, 0.55)
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.38) }
                                    GradientStop { position: 0.14; color: "transparent" }
                                    GradientStop { position: 0.86; color: "transparent" }
                                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.42) }
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.centerIn: parent
                                visible: !root.art
                                text: "NO SCAN"
                                color: CardsTheme.textMuted
                                font.pixelSize: Theme.typePx(11)
                                font.letterSpacing: 1.4
                                font.bold: true
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignTop
                            spacing: 6
                            Text {
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: root.cardName
                                color: CardsTheme.textPrimary
                                font.pixelSize: Theme.tTitle
                                font.bold: true
                                font.family: CardsTheme.fontUi
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                            Text {
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: root.setName + (root.number ? "  ·  " + root.number : "")
                                color: CardsTheme.textMuted
                                font.pixelSize: Theme.typePx(12)
                                font.family: CardsTheme.fontUi
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [
                                        { text: root.rarity, color: CardsTheme.neonCyan },
                                        { text: root.setCode, color: CardsTheme.neonMagenta },
                                        { text: root.number, color: CardsTheme.neonAmber },
                                        { text: root.gradePill, color: CardsTheme.neonAmber }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        visible: String(modelData.text || "").length > 0
                                        radius: 999
                                        implicitHeight: 22
                                        implicitWidth: pillTxt.implicitWidth + 16
                                        color: Qt.rgba(modelData.color.r, modelData.color.g, modelData.color.b, 0.12)
                                        border.width: 2
                                        border.color: modelData.color
                                        Text {
                                            renderType: Theme.textCrisp
                                            id: pillTxt
                                            anchors.centerIn: parent
                                            textFormat: Text.PlainText
                                            text: modelData.text
                                            color: modelData.color
                                            font.pixelSize: Theme.typePx(10)
                                            font.bold: true
                                            font.letterSpacing: 0.6
                                            font.family: CardsTheme.fontUi
                                        }
                                    }
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: root.artist.length > 0
                                textFormat: Text.PlainText
                                text: "Artist  " + root.artist
                                color: CardsTheme.textMuted
                                font.pixelSize: Theme.typePx(11)
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: !!(d && d.lucky_note)
                                text: d ? (d.lucky_note || "") : ""
                                color: CardsTheme.neonAmber
                                font.pixelSize: Theme.typePx(11)
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: !!(root.owned)
                                text: "In vault  ×" + (root.owned ? root.owned.qty : 0)
                                color: CardsTheme.neonCyan
                                font.pixelSize: Theme.typePx(11)
                                font.bold: true
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: root.vaultNote.length > 0
                                text: root.vaultNote
                                color: CardsTheme.successGreen
                                font.pixelSize: Theme.typePx(11)
                                font.bold: true
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 92
                        radius: 12
                        color: Qt.rgba(CardsTheme.neonCyan.r, CardsTheme.neonCyan.g, CardsTheme.neonCyan.b, 0.08)
                        border.width: 2
                        border.color: CardsTheme.neonCyan
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 2
                            Text {
                                renderType: Theme.textCrisp
                                text: "RAW MARKET  ·  TCGPlayer sold comps"
                                color: CardsTheme.neonCyan
                                font.pixelSize: Theme.typePx(10)
                                font.letterSpacing: 1.2
                                font.bold: true
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    renderType: Theme.textCrisp
                                    text: root.money(root.rawBox.market)
                                    color: CardsTheme.textPrimary
                                    font.pixelSize: 26
                                    font.bold: true
                                    font.family: CardsTheme.fontMono
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    renderType: Theme.textCrisp
                                    text: root.arrow(root.rawBox.pct_1d) + "  24h  " + (root.pct(root.rawBox.pct_1d) || "—")
                                    color: root.deltaColor(root.rawBox.pct_1d)
                                    font.pixelSize: Theme.typePx(12)
                                    font.bold: true
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    text: root.arrow(root.rawBox.pct_7d) + "  7d  " + (root.pct(root.rawBox.pct_7d) || "—")
                                    color: root.deltaColor(root.rawBox.pct_7d)
                                    font.pixelSize: Theme.typePx(12)
                                    font.bold: true
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                text: root.rawBox.liquidity
                                      || ((root.rawBox.confidence || "") + (root.rawBox.sample_count ? ("  ·  n=" + root.rawBox.sample_count) : ""))
                                color: root.rawBox.confidence === "low" ? CardsTheme.neonAmber : CardsTheme.textMuted
                                font.pixelSize: Theme.typePx(11)
                            }
                        }
                    }

                    Text {
                        renderType: Theme.textCrisp
                        text: "PRICE TAPE"
                        color: CardsTheme.neonCyan
                        font.pixelSize: Theme.typePx(10)
                        font.letterSpacing: 1.2
                        font.bold: true
                    }

                    Canvas {
                        id: spark
                        Layout.fillWidth: true
                        Layout.preferredHeight: 56
                        visible: root.history && root.history.length > 1
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        Connections {
                            target: root
                            function onHistoryChanged() { spark.requestPaint(); }
                        }
                        onPaint: {
                            var ctx = getContext("2d");
                            ctx.reset();
                            var pts = root.history || [];
                            var vals = [];
                            for (var i = 0; i < pts.length; i++) {
                                var n = Number(pts[i].market);
                                if (!isNaN(n))
                                    vals.push(n);
                            }
                            if (vals.length < 2)
                                return;
                            var lo = Math.min.apply(null, vals);
                            var hi = Math.max.apply(null, vals);
                            var span = (hi - lo) || 1;
                            ctx.strokeStyle = CardsTheme.neonCyan;
                            ctx.lineWidth = 2;
                            ctx.beginPath();
                            for (var j = 0; j < vals.length; j++) {
                                var x = j / (vals.length - 1) * spark.width;
                                var y = spark.height - ((vals[j] - lo) / span) * (spark.height - 8) - 4;
                                if (j === 0)
                                    ctx.moveTo(x, y);
                                else
                                    ctx.lineTo(x, y);
                            }
                            ctx.stroke();
                        }
                    }

                    Text {
                        renderType: Theme.textCrisp
                        visible: !(root.history && root.history.length > 1)
                        text: "Need another daily snapshot before a tape can draw."
                        color: CardsTheme.textMuted
                        font.pixelSize: Theme.typePx(11)
                    }

                    Text {
                        renderType: Theme.textCrisp
                        text: "GRADED SLABS  ·  verified sales only"
                        color: CardsTheme.neonMagenta
                        font.pixelSize: Theme.typePx(10)
                        font.letterSpacing: 1.2
                        font.bold: true
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 8
                        rowSpacing: 8
                        Repeater {
                            model: [
                                { key: "psa9", label: "PSA 9" },
                                { key: "psa10", label: "PSA 10" },
                                { key: "bgs10", label: "BGS 10" },
                                { key: "cgc10", label: "CGC 10" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                radius: 10
                                color: Qt.rgba(CardsTheme.neonMagenta.r, CardsTheme.neonMagenta.g, CardsTheme.neonMagenta.b, 0.08)
                                border.width: 1
                                border.color: Qt.rgba(CardsTheme.neonMagenta.r, CardsTheme.neonMagenta.g, CardsTheme.neonMagenta.b, 0.45)
                                readonly property var slab: root.slabs[modelData.key] || ({})
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 0
                                    Text {
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: modelData.label
                                        color: CardsTheme.neonMagenta
                                        font.pixelSize: Theme.typePx(10)
                                        font.letterSpacing: 1.1
                                        font.bold: true
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        text: root.money(slab.value)
                                        color: CardsTheme.textPrimary
                                        font.pixelSize: Theme.typePx(18)
                                        font.bold: true
                                        font.family: CardsTheme.fontMono
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        text: slab.liquidity || (slab.confidence === "low" ? "Low Data Warning" : "—")
                                        color: slab.confidence === "low" ? CardsTheme.neonAmber : CardsTheme.textMuted
                                        font.pixelSize: Theme.typePx(9)
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: !!(root.slabs.locked && root.slabs.locked.value)
                        Layout.fillWidth: true
                        Layout.preferredHeight: 48
                        radius: 10
                        color: Qt.rgba(CardsTheme.neonAmber.r, CardsTheme.neonAmber.g, CardsTheme.neonAmber.b, 0.10)
                        border.width: 1
                        border.color: CardsTheme.neonAmber
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            Text {
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: "LOCKED SLAB  " + ((root.slabs.locked && root.slabs.locked.label) || "")
                                color: CardsTheme.neonAmber
                                font.pixelSize: Theme.typePx(11)
                                font.bold: true
                                font.letterSpacing: 0.8
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                renderType: Theme.textCrisp
                                text: root.money(root.slabs.locked ? root.slabs.locked.value : null)
                                color: CardsTheme.textPrimary
                                font.pixelSize: Theme.typePx(18)
                                font.bold: true
                                font.family: CardsTheme.fontMono
                            }
                        }
                    }

                }
            }
        }
    }
}
