pragma Singleton
// Nyxus Suxyn — the emoji table. WIP-704 / GAP-B7 / GAP-923.
//
// Data only. `EmojiPicker.qml` is the surface; this is the list it searches,
// kept in its own file so the picker reads as a picker and not as 400 lines
// of table.
//
// ── WHY THIS EXISTS AND rofi-emoji DOES NOT ─────────────────────────────────
// `rofi-emoji` is packaged in BOTH package tiers and referenced by absolutely
// nothing — the obvious wiring, and the wrong one. `WIP-557` is the row where
// the owner said of the right-click menu "the odd one that didn't belong and
// wasn't themed"; the root cause was that the only reachable implementation
// was a rofi front end, and the fix was to build the surface in the shell and
// leave rofi as a fallback nobody sees. Adding a SECOND rofi surface for
// emoji would re-open exactly that, on a keystroke the owner would press
// often. `GAP-923` says so in its own text. So the picker is Quickshell, in
// the build's own glass, like every other transient surface.
//
// ── WHY A TABLE AND NOT A FONT SCAN ─────────────────────────────────────────
// The tempting alternative is to enumerate what `noto-fonts-emoji` actually
// contains at runtime. Qt cannot do that without a font-table parser, and the
// result would be code points with no NAMES — and a picker without names is
// not searchable, which is most of what a picker is for. So the names and
// keywords are committed, and they are what `search()` matches.
//
// ── WHAT SHIPS IT, AND WHY EVERY GLYPH HERE RENDERS ─────────────────────────
// `noto-fonts-emoji` is in `packages.x86_64` AND `packages.x86_64.lean`, so
// the font is on every tier.
//
// UPDATED 2026-12-02: the table is no longer hand-written single code points. The emoji half is the
// full Unicode set (flags, ZWJ sequences, keycaps) generated into EmojiList.js by tools/gen-emoji-list.py
// from the rofi-emoji data file (Unicode emoji-test + CLDR names/keywords); Noto Color Emoji draws every
// sequence. Only the text symbols and kaomoji below are hand-written.
//
// The Symbols group deliberately reaches past emoji into the punctuation and
// maths characters that are genuinely hard to type — `—`, `…`, `±`, `≈`, `→`,
// `©`. GAP-923 asks for an "Emoji / GIF / symbol picker"; those are the
// symbol half, they are one code point each like everything else, and several
// of them will render in the text style rather than the colour one, which is
// correct — they are text.
//
// NOT DONE, and named rather than left as a silent gap: the GIF third of
// GAP-923. A GIF picker is a network client with a search API, a cache and a
// content policy behind it; it is not a table, and pretending otherwise by
// shipping three built-in GIFs would be worse than shipping none.
import Quickshell
import QtQuick
import "EmojiList.js" as EL

Singleton {
    id: data

    // Group order is the order the picker draws them in: the things people
    // reach for most, first.
    readonly property var groups: [
        "Smileys", "People", "Nature", "Food", "Travel",
        "Activity", "Objects", "Symbols", "Flags", "Kaomoji"
    ]
    // Which glyphs take a skin tone: the code points that are Emoji_Modifier_Base (a few ranges and singles).
    // `toned(glyph, n)` puts modifier 1..5 (U+1F3FB..U+1F3FF) right after the first code point, which is where
    // a tone goes in a plain glyph and in a ZWJ sequence alike.
    readonly property var toneRanges: [
        [0x261D, 0x261D], [0x26F9, 0x26F9], [0x270A, 0x270D], [0x1F385, 0x1F385], [0x1F3C2, 0x1F3C4], [0x1F3C7, 0x1F3C7],
        [0x1F3CA, 0x1F3CC], [0x1F442, 0x1F443], [0x1F446, 0x1F450], [0x1F466, 0x1F478], [0x1F47C, 0x1F47C], [0x1F481, 0x1F483],
        [0x1F485, 0x1F487], [0x1F4AA, 0x1F4AA], [0x1F574, 0x1F575], [0x1F57A, 0x1F57A], [0x1F590, 0x1F590], [0x1F595, 0x1F596],
        [0x1F645, 0x1F647], [0x1F64B, 0x1F64F], [0x1F6A3, 0x1F6A3], [0x1F6B4, 0x1F6B6], [0x1F6C0, 0x1F6C0], [0x1F6CC, 0x1F6CC],
        [0x1F90C, 0x1F90C], [0x1F90F, 0x1F90F], [0x1F918, 0x1F91F], [0x1F926, 0x1F926], [0x1F930, 0x1F939], [0x1F93C, 0x1F93E],
        [0x1F977, 0x1F977], [0x1F9B5, 0x1F9B6], [0x1F9B8, 0x1F9B9], [0x1F9BB, 0x1F9BB], [0x1F9CD, 0x1F9CF], [0x1F9D1, 0x1F9DD],
        [0x1FAC3, 0x1FAC5], [0x1FAF0, 0x1FAF8]
    ]
    function canTone(glyph) {
        const s = String(glyph || "");
        if (s.length === 0) return false;
        const c = s.codePointAt(0);
        for (var i = 0; i < data.toneRanges.length; i++)
            if (c >= data.toneRanges[i][0] && c <= data.toneRanges[i][1]) return true;
        return false;
    }
    function toned(glyph, n) {
        if (!n || n < 1 || n > 5 || !data.canTone(glyph)) return glyph;
        const s = String(glyph), c = s.codePointAt(0);
        var rest = s.substring(c > 0xffff ? 2 : 1);
        if (rest.charCodeAt(0) === 0xFE0F) rest = rest.substring(1);
        return String.fromCodePoint(c, 0x1F3FA + n) + rest;
    }

    // The emoji themselves: the full Unicode set (1,900+ base glyphs: every category, flags, ZWJ sequences,
    // keycaps) generated into EmojiList.js by tools/gen-emoji-list.py. Skin tones are applied by `toned()`.
    // { e: the glyph · g: group · n: its name · k: extra search words · h: lower-cased haystack }
    readonly property var emoji: {
        var out = [], L = EL.list;
        for (var i = 0; i < L.length; i++)
            out.push({ g: L[i][1], e: L[i][0], n: L[i][2], k: L[i][3], h: (L[i][2] + " " + L[i][3]).toLowerCase() });
        return out;
    }
    // Text symbols and kaomoji: not emoji, so they are not in the generated list.
    readonly property var extras: [
        { g: "Symbols", e: "©", n: "copyright",                 k: "legal" },
        { g: "Symbols", e: "®", n: "registered",                k: "trademark legal" },
        { g: "Symbols", e: "™", n: "trade mark",                k: "legal" },
        { g: "Symbols", e: "°", n: "degree sign",               k: "temperature angle" },
        { g: "Symbols", e: "€", n: "euro sign",                 k: "currency money" },
        { g: "Symbols", e: "£", n: "pound sign",                k: "currency money" },
        { g: "Symbols", e: "¥", n: "yen sign",                  k: "currency money" },
        { g: "Symbols", e: "±", n: "plus minus sign",           k: "maths tolerance" },
        { g: "Symbols", e: "×", n: "multiplication sign",       k: "maths times" },
        { g: "Symbols", e: "÷", n: "division sign",             k: "maths divide" },
        { g: "Symbols", e: "≈", n: "almost equal to",           k: "maths approx" },
        { g: "Symbols", e: "≠", n: "not equal to",              k: "maths" },
        { g: "Symbols", e: "→", n: "rightwards arrow",          k: "arrow text" },
        { g: "Symbols", e: "←", n: "leftwards arrow",           k: "arrow text" },
        { g: "Symbols", e: "…", n: "horizontal ellipsis",       k: "dots" },
        { g: "Symbols", e: "—", n: "em dash",                   k: "punctuation" },
        { g: "Symbols", e: "·", n: "middle dot",                k: "punctuation separator" },
        { g: "Symbols", e: "✓", n: "check mark",                k: "tick done text" },
        { g: "Symbols", e: "✗", n: "ballot x",                  k: "cross text" },
        { g: "Kaomoji", e: "¯\\_(ツ)_/¯", n: "shrug",              k: "idk whatever" },
        { g: "Kaomoji", e: "(╯°□°)╯︵ ┻━┻", n: "table flip",       k: "angry rage" },
        { g: "Kaomoji", e: "┬─┬ ノ( ゜-゜ノ)", n: "put the table back", k: "calm" },
        { g: "Kaomoji", e: "ಠ_ಠ", n: "disapproval",                  k: "look stare" },
        { g: "Kaomoji", e: "(•‿•)", n: "happy",                      k: "smile" },
        { g: "Kaomoji", e: "(ノ◕ヮ◕)ノ*:･ﾟ✧", n: "sparkles",         k: "magic celebrate" },
        { g: "Kaomoji", e: "(ᵔᴥᵔ)", n: "dog face",                   k: "puppy" },
        { g: "Kaomoji", e: "(=^･ω･^=)", n: "cat face",               k: "kitty" },
        { g: "Kaomoji", e: "ʕ•ᴥ•ʔ", n: "bear",                       k: "teddy" },
        { g: "Kaomoji", e: "(T_T)", n: "crying",                     k: "sad tears" },
        { g: "Kaomoji", e: "(;¬_¬)", n: "side eye",                  k: "suspicious" },
        { g: "Kaomoji", e: "(-_-)zzz", n: "sleeping",                k: "tired" },
        { g: "Kaomoji", e: "\\(^o^)/", n: "cheering",               k: "yay hooray" },
        { g: "Kaomoji", e: "(づ｡◕‿‿◕｡)づ", n: "hug",                k: "hugging" },
        { g: "Kaomoji", e: "(¬‿¬)", n: "smug",                       k: "sly" },
        { g: "Kaomoji", e: "٩(◕‿◕)۶", n: "joy",                     k: "happy excited" },
        { g: "Kaomoji", e: "( ͡° ͜ʖ ͡°)", n: "lenny face",            k: "meme" },
        { g: "Kaomoji", e: "(＾▽＾)", n: "big smile",                  k: "happy" }
    ]
    readonly property var items: data.emoji.concat(data.extras)

    // ── search ──────────────────────────────────────────────────────────
    // Substring, case-folded, over name + keywords. Deliberately not fuzzy:
    // a picker of 250 entries returns a screenful on almost any two letters,
    // and fuzzy matching in that regime mostly returns things you did not
    // mean. Word-start matches sort first so typing "he" puts "heart" above
    // "wastebasket".
    function search(q) {
        const needle = (q || "").trim().toLowerCase();
        if (needle.length === 0) return data.items;
        var lead = [], rest = [];
        for (var i = 0; i < data.items.length; i++) {
            const it = data.items[i];
            const hay = it.h || (it.n + " " + it.k).toLowerCase();
            const at = hay.indexOf(needle);
            if (at < 0) continue;
            if (at === 0 || hay.charAt(at - 1) === " ") lead.push(it);
            else rest.push(it);
        }
        return lead.concat(rest);
    }

    // Deliberately no `byGroup()`. The table is STORED in `groups` order and
    // the picker draws it in table order, so a group filter would be a second
    // way to say the same thing — and an unused function is a promise nobody
    // is keeping. Gate 13q37 checks that every declared group has rows and
    // that no row sits in an undeclared one, which is what `groups` is
    // actually for.
    function find(glyph) {
        for (var i = 0; i < data.items.length; i++)
            if (data.items[i].e === glyph) return data.items[i];
        return null;
    }
}
