.pragma library
// NetLogic.js — the words and decisions of the network surfaces (Q-034), kept out of the QML so
// they can be tested: node tests/test_net_logic.js

// ── captive portal ──
// One toast per sign-in episode. An episode is "this network, still behind its login page"; it ends
// the moment connectivity is anything else, so the next hotel (or the same one after its session
// times out) is announced again.
function portalStep(prevKey, snap) {
    var s = snap || {};
    if (!s.portal)
        return { key: "", fresh: false, cleared: prevKey !== "" };
    var key = "portal:" + String(s.ssid || "");
    return { key: key, fresh: key !== prevKey, cleared: false };
}
function portalSummary(snap) {
    var ssid = String((snap && snap.ssid) || "");
    return ssid !== "" ? "Sign in to " + ssid : "Sign in to this network";
}
function portalBody() {
    return "This Wi-Fi wants you to sign in on a web page before it carries any traffic. Your connection itself is fine.";
}
function wifiTileSub(wifiOn, wifiName, portal) {
    if (!wifiOn) return "Off";
    if (portal) return "Sign in";
    return wifiName || "On";
}

// ── airplane mode ──
function radioWord(k) { return k === "wifi" ? "Wi-Fi" : k === "bt" ? "Bluetooth" : k === "wwan" ? "Mobile data" : k; }
function airplaneSub(view, busy) {
    if (busy) return "Working…";
    if (!view || view.mode === "none") return "No radios";
    if (view.mode === "on") return view.hard_blocked && view.hard_blocked.length ? "On · a hardware switch holds " + view.hard_blocked.map(radioWord).join(", ") : "On";
    if (view.mode === "partial") {
        var on = [];
        for (var k in view.radios) if (view.radios[k]) on.push(radioWord(k));
        return "Partly on · " + on.join(", ") + " still on";
    }
    return "Off";
}
function airplaneDetail(view) {
    if (!view || !view.radios) return "";
    var names = [];
    for (var k in view.radios) names.push(radioWord(k));
    names.sort();
    return names.join(", ");
}

// ── sizes and names ──
function bytesText(n) {
    n = Number(n) || 0;
    if (n < 1000) return n + " B";
    var u = ["KB", "MB", "GB", "TB"], v = n / 1000, i = 0;
    while (v >= 1000 && i < u.length - 1) { v /= 1000; i++; }
    return (v >= 100 ? Math.round(v) : Math.round(v * 10) / 10) + " " + u[i];
}
function pct(done, total) {
    total = Number(total) || 0;
    if (total <= 0) return 0;
    return Math.max(0, Math.min(1, Number(done) / total));
}
function filesSummary(files) {
    files = files || [];
    if (files.length === 0) return "nothing";
    var total = 0;
    for (var i = 0; i < files.length; i++) total += Number(files[i].size) || 0;
    if (files.length === 1) return files[0].name + " · " + bytesText(total);
    return files.length + " files · " + bytesText(total);
}
function urlOf(text) {
    var t = String(text || "").trim();
    return /^https?:\/\/[^\s]+$/i.test(t) ? t : "";
}
function deviceKind(d) {
    var t = String((d && d.type) || "");
    return t === "mobile" ? "Phone" : t === "web" ? "Browser" : t === "headless" ? "Headless" : t === "server" ? "Server" : "Computer";
}
function deviceSub(d) {
    var m = String((d && d.model) || "");
    return (m !== "" && m !== "Nyxus" ? m : deviceKind(d)) + " · " + String((d && d.ip) || "");
}
// the chip / row order: phones first (the common target), then by name
function sortDevices(list) {
    var a = (list || []).slice();
    a.sort(function (x, y) {
        var px = x.type === "mobile" ? 0 : 1, py = y.type === "mobile" ? 0 : 1;
        if (px !== py) return px - py;
        return String(x.alias).toLowerCase() < String(y.alias).toLowerCase() ? -1 : 1;
    });
    return a;
}
function validAddress(s) {
    var m = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?::(\d{1,5}))?$/.exec(String(s || "").trim());
    if (!m) return null;
    for (var i = 1; i <= 4; i++) if (Number(m[i]) > 255) return null;
    var port = m[5] ? Number(m[5]) : 53317;
    if (port < 1 || port > 65535) return null;
    return { ip: m.slice(1, 5).join("."), port: port };
}

// ── QR ──
// Rows of "0101…" → horizontal runs of dark modules {x, y, w}: a 33×33 code is a few hundred
// rectangles instead of a thousand, and a Repeater can draw them.
function qrRuns(rows) {
    var out = [];
    for (var y = 0; y < rows.length; y++) {
        var r = String(rows[y]), x = 0;
        while (x < r.length) {
            if (r[x] === "1") {
                var w = 1;
                while (x + w < r.length && r[x + w] === "1") w++;
                out.push({ x: x, y: y, w: w });
                x += w;
            } else x++;
        }
    }
    return out;
}

// ── hotspot ──
function clientsText(n) {
    return n === 0 ? "Nobody has joined yet" : n === 1 ? "1 device connected" : n + " devices connected";
}
function bandText(b) { return b === "a" ? "5 GHz" : b === "bg" ? "2.4 GHz" : "Automatic"; }
function clientName(c) {
    return (c.name && c.name !== "") ? c.name : (c.ip && c.ip !== "") ? c.ip : c.mac;
}

// ── VPN ──
function vpnSub(v) {
    var bits = [v.kind === "wireguard" ? "WireGuard" : "OpenVPN"];
    if (v.endpoint) bits.push(v.endpoint);
    if (v.autoconnect) bits.push("connects at login");
    if (!v.route_all) bits.push("VPN network only");
    return bits.join(" · ");
}
