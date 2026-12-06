.pragma library
// NetLogic.js — the words and decisions of the network surfaces (Q-034), kept out of the QML so
// they can be tested: node tests/test_net_logic.js

// ── text that comes from the network ──
// A device name, a file name, a message, a Wi-Fi name: whoever is on the network chose it. Qt draws a
// string with a tag in it as rich text (AutoText), so "<font color=red>" would style the card and
// "<img src=file:///…>" would load a local file. Shown text therefore never carries an angle bracket
// (they become the look-alikes ‹ ›) nor a right-to-left override. Copy/Open keep the exact original.
function plain(s) {
    return String(s === undefined || s === null ? "" : s)
        .replace(/</g, "\u2039").replace(/>/g, "\u203a")
        .replace(/[\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, "");
}
// every display string of a nearby-io event, made plain; the message itself is kept in raw_text
function cleanEvent(e) {
    if (!e || typeof e !== "object") return e;
    var o = {};
    for (var k in e) o[k] = e[k];
    if (o.from && typeof o.from === "object") {
        var f = {};
        for (var k2 in o.from) f[k2] = o.from[k2];
        f.alias = plain(f.alias);
        o.from = f;
    }
    if (o.files && o.files.length !== undefined)
        o.files = o.files.map(function (x) {
            if (!x || typeof x !== "object") return plain(x);
            var c = {};
            for (var k3 in x) c[k3] = x[k3];
            c.name = plain(c.name);
            return c;
        });
    if (o.devices && o.devices.length !== undefined)
        o.devices = o.devices.map(function (d) {
            var c = {};
            for (var k4 in d) c[k4] = d[k4];
            c.alias = plain(c.alias); c.model = plain(c.model); c.type = plain(c.type);
            return c;
        });
    if (o.text !== undefined && o.text !== null) { o.raw_text = String(o.text); o.text = plain(o.text); }
    ["to", "name", "error", "alias"].forEach(function (k5) { if (o[k5] !== undefined && o[k5] !== null) o[k5] = plain(o[k5]); });
    return o;
}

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
    var ssid = plain((snap && snap.ssid) || "");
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
    if (view.mode === "unknown") return "Unknown · NetworkManager is not answering";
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
    return (m !== "" && m !== "Nyxus" ? m : deviceKind(d)) + " · " + String((d && d.ip) || "") + deviceMark(d);
}
// Q-034c: how far a device is known to be who it says. https + certificate proven = nothing to add;
// https not proven yet = "not verified" (a send still pins the certificate first); plain http =
// "unencrypted" (a send asks first).
function deviceMark(d) {
    if (!d) return "";
    if (String(d.protocol || "") === "http") return "  ·  unencrypted";
    return d.verified ? "" : "  ·  not verified";
}
// Q-034c D3: a name is not an identity. Two names are "the same" when they read the same: case, spaces,
// invisible and direction marks, compatibility forms and common look-alike letters (Cyrillic/Greek a, e,
// o, p, c, x, y, i, digits 0/1) are folded before comparing.
var LOOKALIKE = { "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "х": "x", "у": "y", "і": "i", "ј": "j", "ѕ": "s",
                  "ԁ": "d", "һ": "h", "ӏ": "l", "ο": "o", "α": "a", "ε": "e", "ι": "i", "κ": "k", "ν": "v", "ρ": "p",
                  "τ": "t", "υ": "u", "χ": "x", "0": "o", "1": "l", "|": "l", "ı": "i", "ɡ": "g" };
function nameKey(s) {
    var t = String(s === undefined || s === null ? "" : s);
    if (typeof t.normalize === "function") t = t.normalize("NFKC");
    t = t.toLowerCase().replace(/[­͏؜ᅟᅠ឴឵᠋-᠏​-‏‪-‮⁠-⁯︀-️﻿]/g, "");
    var o = "";
    for (var i = 0; i < t.length; i++) { var c = t.charAt(i); o += LOOKALIKE[c] !== undefined ? LOOKALIKE[c] : c; }
    return o.replace(/[\s '’`".·_\-]+/g, "");
}
// trusted = { fps: [fingerprint...], names: { fingerprint: name it had when it was marked } }
// "trusted": this fingerprint is marked; "lookalike": another device that uses a trusted device's name
function trustKind(d, trusted) {
    var t = trusted || {}, fps = t.fps || [], names = t.names || {}, fp = String((d && (d.fingerprint)) || "");
    if (fp !== "" && fps.indexOf(fp) >= 0) return "trusted";
    var k = nameKey(d ? d.alias : "");
    if (k === "") return "";
    for (var i = 0; i < fps.length; i++) {
        if (fps[i] === fp) continue;
        if (nameKey(names[fps[i]]) === k) return "lookalike";
    }
    return "";
}
// the Share menu's word after a device's name. Warnings come FIRST (a narrow menu elides the end):
// a copy of a trusted name, then unencrypted / not verified; a marked device says "trusted"
function menuWord(d, trusted) {
    var tk = trustKind(d, trusted), m = deviceMark(d).replace(/^\s*·\s*/, "");
    if (tk === "lookalike") return "NOT trusted · copies a trusted name" + (m !== "" ? " · " + m : "");
    if (tk === "trusted") return m === "unencrypted" ? "unencrypted · marked trusted, never sent to" : "trusted" + (m !== "" ? " · " + m : "");
    return m !== "" ? m : deviceKind(d);
}
// its icon: a warning for any warning, a check for a marked (and proven) device, else its kind
function menuIcon(d, trusted) {
    var tk = trustKind(d, trusted);
    if (tk === "lookalike" || deviceMark(d) !== "") return "warn";
    if (tk === "trusted") return "check";
    return d && d.type === "mobile" ? "phone" : "window";
}
// the Settings row line: kind · ip · mark, then the trust word
function deviceTrustSub(d, trusted) {
    var tk = trustKind(d, trusted);
    return (tk === "lookalike" ? "Not your trusted device: it only uses the same name · " : "") + deviceSub(d)
        + (tk === "trusted" ? "  ·  marked trusted" : "");
}
// the line under an incoming offer: where it came from, and that nobody can prove the sender
function offerOrigin(from, trusted) {
    var f = from || {}, ip = String(f.ip || "");
    if (!f.trusted_label && trustKind({ alias: f.alias, fingerprint: f.fingerprint }, trusted) === "lookalike")
        return "Uses the name of a device you trust, but is NOT that device · from " + ip;
    return f.trusted_label
        ? "Says it is a device you trust · can't be verified · from " + ip
        : "Unverified sender · from " + ip;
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
