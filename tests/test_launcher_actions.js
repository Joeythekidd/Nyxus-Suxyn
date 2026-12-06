// node tests/test_launcher_actions.js — LauncherActions.js: actions, windows and the web row in Start's search (Q-037)
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(__dirname + "/../LauncherActions.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0, n = 0;
const eq = (a, b, m) => { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };
const names = (q, st) => ctx.matchActions(q, st).map(a => a.id);

eq(names("l"), [], "one character offers nothing");
eq(names("lo"), ["lock", "logout"], "lo -> Lock, then Sign out (keyword 'log out')");
eq(names("lock")[0], "lock", "lock first");
eq(names("shut"), ["shutdown"], "shut -> Shut down only");
eq(names("restart"), ["restart"], "restart");
eq(names("reboot"), ["restart"], "keyword reboot");
eq(names("sleep"), ["sleep"], "sleep");
eq(names("power")[0], "shutdown", "power -> Shut down (keyword)");
eq(names("wifi", { wifiOn: true }), ["wifi"], "wifi");
eq(ctx.matchActions("wifi", { wifiOn: true })[0].name, "Turn Wi-Fi off", "on -> says Turn off");
eq(ctx.matchActions("wifi", { wifiOn: false })[0].name, "Turn Wi-Fi on", "off -> says Turn on");
eq(ctx.matchActions("disturb", { dnd: true })[0].name, "Turn Do Not Disturb off", "dnd on -> off");
eq(ctx.matchActions("disturb", { dnd: false })[0].name, "Turn Do Not Disturb on", "dnd off -> on");
eq(names("quiet")[0], "dnd", "keyword quiet");
eq(names("screen")[0], "screenshot", "screen -> screenshot first? (name word)");
eq(names("shot")[0], "screenshot", "shot -> screenshot (contains)");
eq(names("clip"), ["clipboard"], "clipboard");
eq(names("emoji"), ["emoji"], "emoji");
eq(names("task"), ["taskview"], "task view");
eq(names("keyboard"), ["shortcuts"], "keyboard shortcuts");
eq(names("zzzz"), [], "no match");
eq(ctx.matchActions("lock")[0].exec, "@act:lock", "exec token");
eq(ctx.matchActions("lock")[0].kind, "action", "kind");
// every action has a glyph and a name
eq(ctx.actions({}).every(a => a.glyph && a.name && a.exec.indexOf("@act:") === 0), true, "complete rows");
eq(new Set(ctx.actions({}).map(a => a.id)).size, ctx.actions({}).length, "unique ids");

const W = [{ address: "0x1", title: "Report - Notes", app: "Notes" }, { address: "0x2", title: "Terminal", app: "Ghostty" },
           { address: "0x3", title: "", app: "Files" }, { address: "0x4", title: "notes.md", app: "Editor" }];
eq(ctx.matchWindows("n", W).length, 0, "one char: none");
eq(ctx.matchWindows("not", W).map(r => r.address), ["0x4", "0x1"], "title starts, then app/title word");
eq(ctx.matchWindows("ghost", W)[0].name, "Terminal", "match by app name shows the window title");
eq(ctx.matchWindows("files", W)[0].name, "Files", "untitled window falls back to app");
eq(ctx.matchWindows("zz", W), [], "none");
eq(ctx.matchWindows("e", W, 1).length, 0, "short");
eq(ctx.matchWindows("te", W, 1).length, 1, "cap");
eq(ctx.matchWindows("not", W)[0].exec, "@win:0x4", "exec token");

eq(ctx.webRow("a"), null, "too short");
eq(ctx.webRow("a", "", 1).exec, "@web:a", "no-match row takes one character");
eq(ctx.webRow("> ls"), null, "run mode has no web row");
eq(ctx.webRow("tea & cake").exec, "@web:tea & cake", "the row carries the words; the handler encodes them");
eq(ctx.webRow("x y", "Look up %1").name, "Look up x y", "label");
eq(ctx.webRow("x y").icon, "web-browser", "one look: the no-match row's icon");
// D2 / head #77: whatever is typed, the ONE handler opens ONLY the fixed https search address with every character
// but A-Z a-z 0-9 _ . - ~ percent-encoded (Python quote(safe='')), as an argv list ["xdg-open", url]: no shell.
const BASE = "https://duckduckgo.com/?q=";
const hostile = ["\"; rm -rf ~ #", "$(id)", "`id`", "a\nb", "line1\r\nline2", "file:///etc/passwd", "javascript:alert(1)",
                 "zz $(touch /tmp/pwn-s1) \"; rm -rf ~ #", "https://evil.example/x", "--new-window file:///", "mailto:a@b.c",
                 "\u0000x", "it's (quoted)!*", "<b>x</b><img src=x>", "%2F..%2F", "日本語 ü"];
for (const h of hostile) {
    const row = ctx.webRow(h, "", 1);
    const words = row ? row.exec.substring(5) : h;
    const a = ctx.webArgv(words);
    eq(a.length, 2, "argv of two: " + JSON.stringify(h));
    eq(a[0], "xdg-open", "opener is xdg-open (argv, no shell): " + JSON.stringify(h));
    eq(a[1].indexOf(BASE) === 0 && /^[A-Za-z0-9_.~%-]*$/.test(a[1].substring(BASE.length)), true, "only unreserved chars + %XX after the base: " + JSON.stringify(h));
    eq(decodeURIComponent(a[1].substring(BASE.length)), words, "round trip: " + JSON.stringify(h));
}
// the same rule as Python's urllib.parse.quote(s, safe='')
const py = require("child_process").execFileSync("python3", ["-I", "-c",
    "import sys,json,urllib.parse;print(json.dumps([urllib.parse.quote(x, safe='') for x in json.load(sys.stdin)]))"],
    { input: JSON.stringify(hostile.map(h => h.trim())), env: { PATH: "/usr/bin" } }).toString();
eq(hostile.map(h => ctx.quoteAll(h.trim())), JSON.parse(py), "quoteAll == quote(safe='') for every hostile input");
eq(ctx.webUrl(undefined), BASE, "nothing -> empty query");
// D9: a partial word never suspends at once
const sl = (q) => ctx.matchActions(q).filter(a => a.id === "sleep").map(a => a.exec)[0];
eq(sl("sleep"), "@act:sleep", "exact 'sleep' -> instant");
eq(sl("Sleep "), "@act:sleep", "case / spaces do not matter");
eq(sl("suspend"), "@act:sleep", "exact 'suspend' -> instant");
eq(sl("sl"), "@act:sleep?", "'sl' -> needs a second Enter");
eq(sl("slee"), "@act:sleep?", "'slee' -> second Enter");
eq(sl("standby"), "@act:sleep?", "keyword 'standby' -> second Enter");
eq(sl("sus"), "@act:sleep?", "'sus' -> second Enter");
eq(ctx.matchActions("lo")[0].exec, "@act:lock", "Lock stays instant on a partial word");
eq(ctx.matchActions("shut")[0].exec, "@act:shutdown", "Shut down still asks in the session-end card");

// start-allapps: the program that must be installed
eq(ctx.realProgram(["steam", "steam://rungameid/1"]), "steam", "plain");
eq(ctx.realProgram(["env", "GDK_BACKEND=x11", "steam", "%U"]), "steam", "env NAME=value prog");
eq(ctx.realProgram(["/usr/bin/env", "-u", "QT_QPA_PLATFORM", "A=1", "gnome-disks"]), "gnome-disks", "env -u NAME");
eq(ctx.realProgram(["env", "-i", "--", "foo"]), "foo", "env options and --");
eq(ctx.realProgram(["LANG=C", "B=2", "/opt/x/bin/app"]), "/opt/x/bin/app", "leading settings");
eq(ctx.realProgram(["env"]), "env", "env alone is env");
eq(ctx.realProgram([]), "", "nothing");
eq(ctx.realProgram(["flatpak", "run", "org.x.Y"]), "flatpak", "flatpak run is flatpak");

// D7: start_pins as found in settings.json
const D = ["@files", "chromium", "ghostty"];
eq(ctx.sanitizePins(undefined, D), D, "missing -> defaults");
eq(ctx.sanitizePins(null, D), D, "null -> defaults");
eq(ctx.sanitizePins({ a: 1, length: 3 }, D), D, "array-like object -> defaults (no phantom pins)");
eq(ctx.sanitizePins("chromium", D), D, "a string -> defaults");
eq(ctx.sanitizePins(7, D), D, "a number -> defaults");
eq(ctx.sanitizePins([], D), [], "empty array = everything unpinned, kept");
eq(ctx.sanitizePins([1, {}, null, "", "  "], D), D, "nothing usable -> defaults");
eq(ctx.sanitizePins(["chromium", 3, "chromium", "@files", { x: 1 }, "@files", "ghostty"], D), ["chromium", "@files", "ghostty"], "strings only, de-duplicated, order kept");
eq(ctx.sanitizePins(["__proto__", "constructor", "toString"], D), ["__proto__", "constructor", "toString"], "odd names are just names");
const big = []; for (let i = 0; i < 40; i++) big.push("app" + (i % 20));
eq(ctx.sanitizePins(big, D).length, 20, "40 entries with repeats -> 20");
eq(ctx.sanitizePins(D, D) !== D, true, "a copy, never the defaults array itself");

console.log(fails ? fails + " FAILED of " + n : "OK " + n + " checks");
process.exit(fails ? 1 : 0);
