// node tests/test_mail_logic.js — MailLogic.js: search words, snooze times, forgotten attachments, mailto:, identities.
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "..", "MailLogic.js"), "utf8").replace(".pragma library", "");
const S = {}; vm.runInNewContext(src + "\nthis.L={parseQuery,parseDay,matches,serverQuery,laterChoices,nextDays,parseTime,forgotAttachment,addresses,badAddress,lastWord,replaceLast,suggest,mailto,identities,identityFor,inlineImages,ownWords,size,hasFilters};", S);
const L = S.L; let fail = 0, n = 0;
function eq(a, b, what) { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { fail++; console.log("FAIL", what, "got", JSON.stringify(a), "want", JSON.stringify(b)); } }
const q = L.parseQuery('from:ada has:attachment is:unread "lunch plan" subject:"big day" after:2026-11-01 harbour', Date.UTC(2026, 11, 4));
eq(q.from, ["ada"], "from:"); eq(q.attach, true, "has:attachment"); eq(q.unread, true, "is:unread"); eq(q.subject, ["big day"], "quoted subject:");
eq(q.words, ["lunch plan", "harbour"], "words"); eq(new Date(q.after * 1000).getDate(), 1, "after: local midnight"); eq(q.chips.length, 5, "chips");
eq(L.hasFilters(L.parseQuery("hello")), false, "plain words: no filters");
const q2 = L.parseQuery("older_than:7d larger:2M is:starred in:anywhere is:vip", Date.UTC(2026, 11, 4));
eq(Math.round((Date.UTC(2026, 11, 4) / 1000 - q2.before) / 86400), 7, "older_than"); eq(q2.larger, 2097152, "larger:2M"); eq([q2.starred, q2.everywhere, q2.vip], [true, true, true], "is:starred in:anywhere is:vip");
eq(L.parseQuery("weird:thing").words, ["weird:thing"], "unknown key stays a word");
const m = { from: { name: "Ada Lovelace", email: "ada@example.org" }, to: [{ name: "Sam", email: "sam@x.org" }], subject: "Lunch plan", snippet: "by the harbour", seen: false, attach: true, date: Date.UTC(2026, 10, 20) / 1000, size: 10 };
eq(L.matches(q, Object.assign({}, m, { subject: "Lunch plan big day" })), true, "row matches"); eq(L.matches(L.parseQuery("is:read"), m), false, "is:read vs unread");
eq(L.matches(L.parseQuery("to:sam"), m), true, "to:"); eq(L.matches(L.parseQuery("is:vip"), m, { "ada@example.org": true }), true, "is:vip");
eq(L.serverQuery(q).attach, true, "server query keeps has:attachment"); eq(L.serverQuery(q).chips, undefined, "server query drops chips");
// times: Thursday 2026-12-03 10:00 local
const thu = new Date(2026, 11, 3, 10, 0).getTime(), c = L.laterChoices(thu), ids = c.map(x => x.id);
eq(ids, ["later", "evening", "tomorrow", "weekend", "nextweek"], "snooze choices on a Thursday morning");
eq(new Date(c[2].when).getHours(), 8, "tomorrow 8:00"); eq(new Date(c[3].when).getDay(), 6, "weekend = Saturday"); eq(new Date(c[4].when).getDay(), 1, "next week = Monday");
eq(L.laterChoices(new Date(2026, 11, 5, 21, 0).getTime()).map(x => x.id), ["tomorrow", "nextweek"], "Saturday night: no later today / weekend");
eq(L.nextDays(thu, 3).map(d => d.rel), [0, 1, 2], "date picker days"); eq(L.parseTime("1:30 pm"), [13, 30], "time 1:30 pm"); eq(L.parseTime("25:00"), null, "bad time");
eq(L.forgotAttachment("Hi,\nI've attached the plan.\n-- \nSam"), "attached", "forgot attachment"); eq(L.forgotAttachment("Hi\n> see the attached file\nthanks"), "", "quoted text does not count");
eq(L.forgotAttachment("Hi\n-- \nattachment policy footer"), "", "signature does not count"); eq(L.forgotAttachment("Voici la pièce jointe"), "pièce jointe", "French");
eq(L.addresses("Ada <ada@x.org>, bob@y.com; "), ["ada@x.org", "bob@y.com"], "addresses"); eq(L.badAddress("ada@x.org, nope"), "nope", "bad address");
eq(L.replaceLast("ada@x.org, gr", "Grace <grace@y.net>"), "ada@x.org, Grace <grace@y.net>, ", "completion replaces the last word");
const cs = [{ name: "Grace Hopper", email: "grace@example.net" }, { name: "Ada Lovelace", email: "ada@example.org" }, { name: "Bob", email: "bob.grace@x.org" }];
eq(L.suggest(cs, "gr", [], 5).map(x => x.email), ["grace@example.net", "bob.grace@x.org"], "suggest: starts first, then contains");
eq(L.suggest(cs, "lov", ["ada@example.org"], 5), [], "suggest skips ones already typed");
eq(L.mailto("mailto:ada@x.org?cc=bob@y.com&subject=Hello%20there&body=Line%201%0D%0ALine%202"), { to: "ada@x.org", cc: "bob@y.com", bcc: "", subject: "Hello there", body: "Line 1\nLine 2" }, "mailto parsed");
eq(L.mailto("mailto:?to=a@x.org&to=b@y.org").to, "a@x.org, b@y.org", "mailto to= params");
const accs = [{ id: "a1", name: "Sam", email: "sam@x.org", signature: "S", identities: [{ name: "Sam W", email: "work@x.org" }] }, { id: "a2", email: "me@icloud.com" }];
const ids2 = L.identities(accs); eq(ids2.map(i => i.email), ["sam@x.org", "work@x.org", "me@icloud.com"], "identities"); eq(ids2[1].signature, "S", "alias inherits the signature");
eq(L.identityFor(ids2, "a1", [{ email: "WORK@x.org" }]).email, "work@x.org", "reply comes from the address it was sent to"); eq(L.identityFor(ids2, "a1", [{ email: "z@z" }]).email, "sam@x.org", "else the main one");
eq(L.inlineImages('<p>x</p><img src="file:///a/b%20c.png" width="9"><img src="file:///a/b%20c.png">'), ["/a/b c.png"], "inline pictures");
eq(L.ownWords("\n\n-- \nSam\n\nOn x wrote:\n> hi", "Sam"), "On x wrote:", "own words skip quotes + signature"); eq(L.size(1536), "2 KB", "size");
console.log(fail ? "mail-logic: " + fail + "/" + n + " FAILED" : "mail-logic: " + n + " checks PASS"); process.exit(fail ? 1 : 0);
