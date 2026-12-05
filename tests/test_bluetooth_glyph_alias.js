// node tests/test_bluetooth_glyph_alias.js — S04-25: the name "bluetooth" (Start's Bluetooth tile) is an alias of the bt glyph
const fs = require("fs");
const src = fs.readFileSync(__dirname + "/../SetIcons.js", "utf8");
if (!/"bluetooth":\s*"bt"/.test(src)) { console.error("FAIL: no bluetooth -> bt alias"); process.exit(1); }
if (!/"f294": "bt"/.test(src)) { console.error("FAIL: bt glyph code point missing"); process.exit(1); }
console.log("ok");
