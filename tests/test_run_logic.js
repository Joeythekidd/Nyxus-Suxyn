// node tests/test_run_logic.js — RunLogic.js: what the Run dialog does with the typed line (Q-037)
const fs = require("fs"), vm = require("vm"), cp = require("child_process");
const src = fs.readFileSync(__dirname + "/../RunLogic.js", "utf8").replace(/^\.pragma library/m, "");
const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);
let fails = 0, n = 0;
const eq = (a, b, m) => { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { console.error("FAIL", m, JSON.stringify(a), "!=", JSON.stringify(b)); fails++; } };
const H = "/home/sample";

// classification
eq(ctx.classify("", { home: H }).kind, "empty", "empty");
eq(ctx.classify("   ", { home: H }).kind, "empty", "blank");
eq(ctx.classify("https://example.org/a b".split(" ")[0], { home: H }), { kind: "url", url: "https://example.org/a" }, "https url");
eq(ctx.classify("example.org", { home: H }), { kind: "url", url: "https://example.org" }, "bare domain");
eq(ctx.classify("www.example.org/x?y=1", { home: H }).url, "https://www.example.org/x?y=1", "www");
eq(ctx.classify("mailto:a@b.org", { home: H }), { kind: "url", url: "mailto:a@b.org" }, "mailto");
eq(ctx.classify("notes.txt", { home: H }).kind, "command", "a file name is not a web address");
eq(ctx.classify("setup.sh", { home: H }).kind, "command", "script name");
eq(ctx.classify("example.dev", { home: H }).kind, "url", "dev domain");
eq(ctx.classify("./notes.txt", { home: H }), { kind: "path", path: "./notes.txt" }, "relative file");
eq(ctx.classify("~/Documents", { home: H }), { kind: "path", path: H + "/Documents" }, "tilde path");
eq(ctx.classify("$HOME/bin/tool", { home: H }), { kind: "path", path: H + "/bin/tool" }, "HOME var");
eq(ctx.classify("/etc", { home: H }), { kind: "path", path: "/etc" }, "abs path");
eq(ctx.classify("~", { home: H }), { kind: "path", path: H }, "tilde alone");
eq(ctx.classify("'/home/sample/My Docs/a b.txt'", { home: H }), { kind: "path", path: "/home/sample/My Docs/a b.txt" }, "quoted path with spaces");
eq(ctx.classify("~/My\\ Docs", { home: H }), { kind: "path", path: H + "/My Docs" }, "escaped space");
eq(ctx.classify("/usr/bin/ls -la", { home: H }).kind, "command", "path with args is a command line");
eq(ctx.classify("ls ~ | wc -l", { home: H }).kind, "command", "pipe");
eq(ctx.classify("ghostty", { home: H }), { kind: "command", line: "ghostty", word: "ghostty" }, "plain command");
eq(ctx.classify("FOO=1 BAR='x y' env", { home: H }).word, "env", "assignments skipped");
eq(ctx.classify("'my tool' --x", { home: H }).word, "my tool", "quoted first word");
eq(ctx.classify("~/bin/x --y", { home: H }).word, H + "/bin/x", "home in first word");

// first word
eq(ctx.firstWord("  sudo ls"), "sudo", "leading space");
eq(ctx.firstWord("a\\ b c"), "a b", "escaped space");
eq(ctx.firstWord("X=1"), "X=1", "only an assignment stays");

// launch argv
eq(ctx.launchArgv({ kind: "url", url: "https://e.org" }, "exec", {}), ["xdg-open", "https://e.org"], "url argv");
eq(ctx.launchArgv({ kind: "path", path: "/etc" }, "open", {}), ["xdg-open", "/etc"], "open folder");
eq(ctx.launchArgv({ kind: "path", path: "/x/it's" }, "exec", {})[4], "'/x/it'\\''s'", "exec path quoted");
eq(ctx.launchArgv({ kind: "command", line: "echo hi" }, "exec", {}), ["setsid", "-f", "sh", "-c", "echo hi"], "command argv");
const t = ctx.launchArgv({ kind: "command", line: "top" }, "exec", { terminal: true });
eq(t.slice(0, 5), ["setsid", "-f", "ghostty", "-e", "sh"], "terminal wrap");
eq(/^top; printf .*read _$/.test(t[6]), true, "terminal keeps the window");

// the probe, run for real in a sealed shell (sh only, no PATH leak)
const probe = (kind, x, env) => cp.execFileSync("/bin/sh", ["-c", ctx.PROBE, "p", kind, x], { env: env || { PATH: "/usr/bin" } }).toString().trim();
eq(probe("path", "/usr"), "open", "dir opens");
eq(probe("path", "/usr/bin/env"), "exec", "executable file runs");
eq(probe("path", "/etc/hostname"), "open", "plain file opens");
eq(probe("path", "/no/such/thing"), "none", "missing path");
eq(probe("command", "sh"), "exec", "command on PATH");
eq(probe("command", "definitely-not-a-program-q037"), "none", "missing command");
eq(probe("command", "echo"), "exec", "builtin counts");

// messages
eq(ctx.missingText({ kind: "command", word: "fooo" }, "fooo --x"), "Nyxus can’t find ‘fooo’. Check the name and try again.".replace("’t", "'t"), "missing command text");
eq(ctx.missingText({ kind: "path" }, "~/x"), "Nyxus can't find ‘~/x’. Check that the path is right and try again.", "missing path text");

// history
eq(ctx.pushHistory(["a", "b", "c"], "b", 30), ["b", "a", "c"], "move to front");
eq(ctx.pushHistory(["a"], "  ", 30), ["a"], "blank not stored");
eq(ctx.pushHistory(["a", "b", "c"], "d", 3), ["d", "a", "b"], "cap");
eq(ctx.complete(["firefox", "files", "fish"], "fi"), "firefox", "newest match first");
eq(ctx.complete(["firefox"], "firefox"), "", "no completion of the whole line");
eq(ctx.complete(["Firefox"], "fire"), "Firefox", "case-insensitive");
eq(ctx.complete(["a"], ""), "", "nothing typed");
eq(ctx.matches(["ls -la", "htop", "pls"], "ls"), ["ls -la", "pls"], "contains");
eq(ctx.matches(["x", "y"], ""), ["x", "y"], "all when empty");

console.log(fails ? fails + " FAILED of " + n : "OK " + n + " checks");
process.exit(fails ? 1 : 0);
