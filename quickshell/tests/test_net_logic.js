// node tests/test_net_logic.js — NetLogic.js: the words and decisions of the Q-034 network surfaces
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../NetLogic.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0;
const eq = (a, b, m) => { if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };

// portal episodes: told once per network, again after it clears
let s = ctx.portalStep("", { portal: true, ssid: "Hotel Guest" });
eq([s.fresh, s.key, s.cleared], [true, "portal:Hotel Guest", false], "first portal");
let s2 = ctx.portalStep(s.key, { portal: true, ssid: "Hotel Guest" });
eq([s2.fresh, s2.cleared], [false, false], "same episode is silent");
let s3 = ctx.portalStep(s.key, { portal: false, state: "full" });
eq([s3.fresh, s3.cleared, s3.key], [false, true, ""], "signed in clears");
eq(ctx.portalStep("", { portal: false }).cleared, false, "nothing to clear");
eq(ctx.portalStep("portal:A", { portal: true, ssid: "B" }).fresh, true, "another network is a new episode");
eq(ctx.portalStep("", null).fresh, false, "null snapshot");
eq(ctx.portalStep("", { portal: true, ssid: "" }).key, "portal:", "no ssid still an episode");
eq(ctx.portalSummary({ ssid: "Airport WiFi" }), "Sign in to Airport WiFi", "toast title");
eq(ctx.portalSummary({ ssid: "" }), "Sign in to this network", "toast title without ssid");
eq(ctx.wifiTileSub(true, "Home", true), "Sign in", "tile sign in");
eq(ctx.wifiTileSub(true, "Home", false), "Home", "tile name");
eq(ctx.wifiTileSub(false, "Home", true), "Off", "tile off beats portal");
eq(ctx.wifiTileSub(true, "", false), "On", "tile on");

// airplane
eq(ctx.airplaneSub({ mode: "off", radios: {} }, false), "Off", "off");
eq(ctx.airplaneSub({ mode: "on", radios: {}, hard_blocked: [] }, false), "On", "on");
eq(ctx.airplaneSub({ mode: "on", radios: {}, hard_blocked: ["bt"] }, false), "On · a hardware switch holds Bluetooth", "hard");
eq(ctx.airplaneSub({ mode: "partial", radios: { wifi: false, bt: true, wwan: true } }, false), "Partly on · Bluetooth, Mobile data still on", "partial");
eq(ctx.airplaneSub({ mode: "none" }, false), "No radios", "none");
eq(ctx.airplaneSub({ mode: "off" }, true), "Working…", "busy");
eq(ctx.airplaneDetail({ radios: { wifi: true, bt: true, wwan: false } }), "Bluetooth, Mobile data, Wi-Fi", "detail sorted");

// sizes / progress / summaries
eq([ctx.bytesText(0), ctx.bytesText(999), ctx.bytesText(1500), ctx.bytesText(4200000), ctx.bytesText(123456789), ctx.bytesText(3e12)], ["0 B", "999 B", "1.5 KB", "4.2 MB", "123 MB", "3 TB"], "bytes");
eq([ctx.pct(5, 10), ctx.pct(0, 0), ctx.pct(20, 10), ctx.pct(-1, 10)], [0.5, 0, 1, 0], "pct");
eq(ctx.filesSummary([{ name: "a.jpg", size: 2000000 }]), "a.jpg · 2 MB", "one file");
eq(ctx.filesSummary([{ name: "a", size: 1000 }, { name: "b", size: 2000 }]), "2 files · 3 KB", "many files");
eq(ctx.filesSummary([]), "nothing", "empty");
eq([ctx.urlOf("https://a.test/x?y=1"), ctx.urlOf(" http://a.test "), ctx.urlOf("hello https://a.test"), ctx.urlOf("javascript:alert(1)"), ctx.urlOf("file:///etc/passwd")], ["https://a.test/x?y=1", "http://a.test", "", "", ""], "urls");

// devices
eq(ctx.deviceKind({ type: "mobile" }), "Phone", "phone");
eq(ctx.deviceKind({ type: "desktop" }), "Computer", "computer");
eq(ctx.deviceSub({ type: "mobile", model: "iPhone", ip: "10.0.0.5", protocol: "https", verified: true }), "iPhone · 10.0.0.5", "model shown");
eq(ctx.deviceSub({ type: "desktop", model: "Nyxus", ip: "10.0.0.6", protocol: "https", verified: true }), "Computer · 10.0.0.6", "own model hidden");
// Q-034c: the Share menu and Settings say how far a device is known to be who it says
eq(ctx.deviceMark({ protocol: "https", verified: true }), "", "proven: no mark");
eq(ctx.deviceMark({ protocol: "https", verified: false }), "  ·  not verified", "https, not proven yet");
eq(ctx.deviceMark({ protocol: "http", verified: false }), "  ·  unencrypted", "plain http");
eq(ctx.deviceMark({ protocol: "http", verified: true }), "  ·  unencrypted", "http is unencrypted whatever else");
eq(ctx.deviceSub({ type: "mobile", ip: "10.0.0.7", protocol: "http" }), "Phone · 10.0.0.7  ·  unencrypted", "sub carries the mark");
eq(ctx.offerOrigin({ ip: "10.0.0.8", trusted_label: true }), "Says it is a device you trust · can't be verified · from 10.0.0.8", "trusted is a label");
eq(ctx.menuWord({ type: "mobile", protocol: "https", verified: true }), "Phone", "menu: kind when proven");
eq(ctx.menuWord({ type: "mobile", protocol: "https", verified: false }), "not verified", "menu: warning first");
eq(ctx.menuWord({ type: "desktop", protocol: "http" }), "unencrypted", "menu: unencrypted first");
eq(ctx.offerOrigin({ ip: "10.0.0.9" }), "Unverified sender · from 10.0.0.9", "unknown sender");
// Q-034c D3: a marked device says "trusted"; ANY other device using a trusted device's name is flagged
const T = { fps: ["aa11"], names: { aa11: "Robin phone" } };
const real = { fingerprint: "aa11", alias: "Robin phone", type: "mobile", protocol: "https", verified: true };
const clone = { fingerprint: "bb22", alias: "Robin phone", type: "mobile", protocol: "https", verified: true };
eq(ctx.trustKind(real, T), "trusted", "marked fingerprint");
eq(ctx.trustKind(clone, T), "lookalike", "same name, other fingerprint");
eq(ctx.menuWord(real, T), "trusted", "menu: trusted word");
eq(ctx.menuIcon(real, T), "check", "menu: trusted icon");
eq(ctx.menuWord(clone, T).indexOf("NOT trusted"), 0, "menu: clone warning first");
eq(ctx.menuIcon(clone, T), "warn", "menu: clone icon");
for (const n of ["robin  PHONE", "Robin\u200bphone", "R\u043ebin ph\u043ene", "Robin phone\u202e", "Ｒｏｂｉｎ ｐｈｏｎｅ", "Robin-phone", "R0bin phone"])
    eq(ctx.trustKind({ fingerprint: "cc", alias: n }, T), "lookalike", "look-alike name " + JSON.stringify(n));
// Q-034d: the verifier's round-2 look-alikes: invisible code points and rarer look-alike letters
for (const n of ["Robin phone\u2800", "Robin\u2800phone", "Robin phone\u{E0020}", "R\u{E0041}obin phone", "Robin phone\u3164", "Robin phone\u115f",
                 "Robin phone\u034f", "Robin\u2060phone", "Robin phone\u180e", "R\u00adobin phone".replace("R\u00ado", "Ro"),
                 "R\u0585bin ph\u0585ne", "Robin p\u029cone", "\u0280obin phone", "Robin phone\ufe0f", "Robin\u3000phone", "Robin\u2009phone",
                 "\ud835\udc11obin phone", "Rob\u0131n phone", "Robin  ph\u00f3ne", "Robin phone\u0301"])
    eq(ctx.trustKind({ fingerprint: "cc", alias: n }, T), "lookalike", "Q-034d look-alike " + JSON.stringify(n));
const R2 = { fps: ["aa"], names: { aa: "Jobin phone" } };
for (const n of ["Jobin phone\u2800", "Jobin phone\u{E0020}", "Jobin ph\u0585ne", "Jobin p\u029cone", "\u0237obin phone", "Jobin pho\u2800ne",
                 "Jobin p\u04bbone", "Jobin phone\u200b", "Jobin phone\u2062"])
    eq(ctx.trustKind({ fingerprint: "bb", alias: n }, R2), "lookalike", "Q-034d verifier list " + JSON.stringify(n));
eq(ctx.trustKind({ fingerprint: "bb", alias: "Josef phone" }, R2), "", "a near name is not a copy");
eq(ctx.trustKind({ fingerprint: "bb", alias: "Jobin phones" }, R2), "", "an extra letter is not a copy");
eq(ctx.trustKind({ fingerprint: "bb", alias: "\u2800\u200b" }, R2), "", "an all-invisible name matches nothing");
eq(ctx.nameKey("\u2800"), "", "braille blank folds to empty");
// Q-034d fix round 1 (verifier r3): D1 every Unicode Format character is dropped
for (const cp of [0xfff9, 0xfffa, 0xfffb, 0x13430, 0x1343f, 0x70f, 0x600, 0x605, 0x6dd, 0x890, 0x891, 0x8e2, 0x110bd, 0x110cd, 0xad, 0x200b, 0xe0001])
    eq(ctx.trustKind({ fingerprint: "cc", alias: "Robin phone" + String.fromCodePoint(cp) }, T), "lookalike", "D1 Cf U+" + cp.toString(16));
eq(ctx.nameKey("a\ufffbb"), "ab", "D1 interlinear annotation dropped");
// D2 case is folded BEFORE the confusables step too (capital I must not turn into l first)
for (const n of ["ROBIN PHONE", "RobIn phone", "robin PHONE"])
    eq(ctx.trustKind({ fingerprint: "cc", alias: n }, T), "lookalike", "D2 case " + n);
const T3 = { fps: ["a1", "a2", "a3", "a4", "a5"], names: { a1: "Office laptop", a2: "Kim laptop", a3: "iris phone", a4: "Mia iPad", a5: "Iris phone" } };
for (const n of ["OFFICE LAPTOP", "KIM LAPTOP", "Iris phone", "MIA IPAD", "mia ipad"])
    eq(ctx.trustKind({ fingerprint: "zz", alias: n }, T3), "lookalike", "D2 case " + n);
// D3 a name that carries the trust word, or a look-alike dot, is a copy
for (const n of ["Robin phone  \u00b7  trusted", "Robin phone \u2022 trusted", "Robin phone \u2219 trusted", "Robin phone \u22c5 trusted", "Robin phone \u2027 trusted",
                 "Robin phone \u30fb trusted", "Robin phone - trusted", "Robin phone (trusted)", "Robin phone verified", "Trusted Robin phone", "Robin phone \u00b7 trusted \u00b7 verified"])
    eq(ctx.trustKind({ fingerprint: "cc", alias: n }, T), "lookalike", "D3 status word " + JSON.stringify(n));
eq(ctx.trustKind({ fingerprint: "cc", alias: "Robin phone 2" }, T), "", "a number after the name is not a copy");
eq(ctx.trustKind({ fingerprint: "cc", alias: "Robin phones" }, T), "", "still no false positive");
eq(ctx.trustKind({ fingerprint: "cc", alias: "Mariana" }, { fps: ["j"], names: { j: "Maria" } }), "", "Mariana is not Maria");
eq(ctx.trustKind({ fingerprint: "cc", alias: "Marian" }, { fps: ["j"], names: { j: "Maria" } }), "", "Marian is not Maria");
eq(ctx.trustKind({ fingerprint: "cc", alias: "Office laptop" }, T), "", "a different name is fine");
eq(ctx.trustKind({ fingerprint: "cc", alias: "Office laptop" }, null), "", "no trusted list");
eq(ctx.menuWord({ fingerprint: "aa11", alias: "Robin phone", protocol: "https", verified: false }, T), "trusted · not verified", "trusted, proof pending");
eq(ctx.menuWord({ fingerprint: "aa11", alias: "Robin phone", protocol: "http" }, T), "unencrypted · marked trusted, never sent to", "trusted http");
eq(ctx.menuWord({ fingerprint: "bb22", alias: "Robin phone", protocol: "http" }, T), "NOT trusted · copies a trusted name · unencrypted", "clone over http");
eq(ctx.offerOrigin({ ip: "10.0.0.3", alias: "Robin phone", fingerprint: "bb22" }, T), "Uses the name of a device you trust, but is NOT that device · from 10.0.0.3", "offer from a clone");
eq(ctx.offerOrigin({ ip: "10.0.0.3", alias: "Robin phone", fingerprint: "aa11", trusted_label: true }, T), "Says it is a device you trust · can't be verified · from 10.0.0.3", "offer claiming the trusted id");
eq(ctx.deviceTrustSub(real, T), "Phone · ", "settings sub carries no trust word (the chip does)");
eq([ctx.menuHint(real, T), ctx.menuHint(clone, T), ctx.trustTone(real, T), ctx.trustTone(clone, T)], ["trusted", "NOT trusted", "ok", "hot"], "Q-034d D3: own-element word and tone");
eq(ctx.menuHint({ fingerprint: "zz", alias: "x", type: "mobile", protocol: "http" }, T), "unencrypted", "hint: unencrypted");
eq(ctx.sortDevices([{ alias: "zeta", type: "desktop" }, { alias: "Alpha", type: "desktop" }, { alias: "Pixel", type: "mobile" }]).map(d => d.alias), ["Pixel", "Alpha", "zeta"], "phones first");
eq(ctx.validAddress("192.168.1.20"), { ip: "192.168.1.20", port: 53317 }, "addr");
eq(ctx.validAddress("10.0.0.2:8080"), { ip: "10.0.0.2", port: 8080 }, "addr port");
eq([ctx.validAddress("300.1.1.1"), ctx.validAddress("1.2.3"), ctx.validAddress("a.b.c.d"), ctx.validAddress("1.2.3.4:0"), ctx.validAddress("1.2.3.4:99999"), ctx.validAddress("")], [null, null, null, null, null, null], "bad addrs");

// QR runs reproduce the grid exactly
const rows = ["1101", "0000", "1111", "0110"];
const runs = ctx.qrRuns(rows);
eq(runs, [{ x: 0, y: 0, w: 2 }, { x: 3, y: 0, w: 1 }, { x: 0, y: 2, w: 4 }, { x: 1, y: 3, w: 2 }], "runs");
const back = rows.map(() => Array(4).fill("0"));
runs.forEach(r => { for (let i = 0; i < r.w; i++) back[r.y][r.x + i] = "1"; });
eq(back.map(r => r.join("")), rows, "runs round-trip");
eq(ctx.qrRuns([]), [], "empty qr");

// hotspot / vpn
eq([ctx.clientsText(0), ctx.clientsText(1), ctx.clientsText(3)], ["Nobody has joined yet", "1 device connected", "3 devices connected"], "clients");
eq([ctx.bandText("a"), ctx.bandText("bg"), ctx.bandText("")], ["5 GHz", "2.4 GHz", "Automatic"], "band");
eq([ctx.clientName({ name: "pixel", ip: "1.1.1.1", mac: "m" }), ctx.clientName({ name: "", ip: "1.1.1.1", mac: "m" }), ctx.clientName({ mac: "m" })], ["pixel", "1.1.1.1", "m"], "client name");
eq(ctx.vpnSub({ kind: "wireguard", endpoint: "a.test:1", autoconnect: true, route_all: false }), "WireGuard · a.test:1 · connects at login · VPN network only", "vpn sub");
eq(ctx.vpnSub({ kind: "openvpn", route_all: true }), "OpenVPN", "vpn sub plain");

// Gate 2 D7: text from the network is never markup
eq(ctx.plain('<font color="red"><b>RICH</b></font>'), '\u2039font color="red"\u203a\u2039b\u203aRICH\u2039/b\u203a\u2039/font\u203a', "tags lose their brackets");
eq(/[<>]/.test(ctx.plain("<img src=file:///etc/passwd>")), false, "no angle bracket survives");
eq(ctx.plain("\u202egnp.exe"), "gnp.exe", "no right-to-left override");
eq(ctx.plain(null), "", "null is empty");
eq(ctx.portalSummary({ ssid: "<b>Free</b>" }), "Sign in to \u2039b\u203aFree\u2039/b\u203a", "portal ssid is plain");
const ev = ctx.cleanEvent({ event: "incoming", from: { alias: "<i>x</i>", fingerprint: "ab" }, files: [{ name: "<b>a</b>.txt", size: 1 }],
                            text: "<a href=x>link</a>", devices: [{ alias: "<u>p</u>", model: "<s>m</s>", type: "mobile" }], error: "<b>e</b>" });
eq([/[<>]/.test(JSON.stringify([ev.from.alias, ev.files[0].name, ev.text, ev.devices[0].alias, ev.devices[0].model, ev.error])), ev.raw_text, ev.from.fingerprint],
   [false, "<a href=x>link</a>", "ab"], "cleanEvent: every display string plain, the message kept raw for Copy");

if (fails) { console.error(fails + " failure(s)"); process.exit(1); }
console.log("net-logic: all passed");
// head HF1 (Q-034d r2): separators ":" "/" and check marks after a trusted name
for (const n of ["Robin phone: trusted", "Robin phone/trusted", "Robin phone ✓", "Robin phone✔", "Robin phone, safe!"])
    eq(ctx.trustKind({ fingerprint: "cc", alias: n }, T), "lookalike", "HF1 look-alike " + JSON.stringify(n));
eq(ctx.trustKind({ fingerprint: "cc", alias: "Kitchen speaker" }, T), "", "HF1: an unrelated name stays plain");
if (fails) { console.error(fails + " failed (HF1)"); process.exit(1); }
