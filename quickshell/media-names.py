#!/usr/bin/env python3
"""media-names.py: who sings what, read from the name of a file (T-0261).

A downloaded song carries no tags; all there is is a name like
    Artist - Title ft. Somebody (Official Audio) [a1B2c3D4e5F].mp3
This reads it in two steps. `split` looks at one name alone and says what could be the artist and what the title.
`Names` has seen all names of a library and says how certain that is: an artist who is there with other songs too, or
in the tags of another file, is one; a name nobody else has is not taken for one only because it stands on the left.

What is not certain is said so (`sure` False), and the song goes on under its file name. A wrong artist is worse than none.
Nothing here opens, renames or writes a file: names in, words out. Standard library only.
"""
from __future__ import annotations

import re
import unicodedata
from collections import Counter, defaultdict

VERSION = 1              # another number: every name is read again
SURE = 0.9               # from here on a reading is shown as the song's name

# ── letters ─────────────────────────────────────────────────────────────────
# What yt-dlp writes where a file name may not hold the sign, and every kind of dash and quote as one.
_SIGNS = {ord(c): to for to, signs in (
    ("|", "｜"), ('"', "＂“”„‟«»"), ("/", "⧸"), (":", "："), ("?", "？"), ("*", "＊"), ("<", "＜"), (">", "＞"), ("\\", "⧹"),
    ("&", "＆"), ("(", "（"), (")", "）"), ("[", "［"), ("]", "］"), ("'", "‘’‚‛`´′"), ("-", "‐‑‒−﹣－"), ("—", "―"),
    (" ", "\u00a0\u3000\u2009\u202f")) for c in signs}
_SIGNS.update({c: None for c in (0x200b, 0x200c, 0x200d, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e,
                                 0x2060, 0x2066, 0x2067, 0x2068, 0x2069, 0xfeff, 0xfe0f, 0xfe0e, 0xad)})
_ID = re.compile(r"\s*\[([A-Za-z0-9_-]{11})\]\s*$")


def _picture(c: str) -> bool:
    """An emoji or another sign that is no part of a name (♥, 🎵). $, +, =, | and ° are."""
    return unicodedata.category(c) == "So" and c not in "°©®™№" or 0x1f000 <= ord(c) <= 0x1faff


def plain(text: str) -> str:
    """The text with one sign for each meaning, no pictures and single spaces."""
    text = unicodedata.normalize("NFC", text).translate(_SIGNS)
    return " ".join("".join(" " if _picture(c) or c in "\t\n\r" else c for c in text).split())


def stem_id(stem: str) -> tuple[str, str]:
    """"Name [a1B2c3D4e5F]" -> ("Name", "a1B2c3D4e5F"); a name without one stays as it is."""
    m = _ID.search(stem)
    return (stem[:m.start()].strip() or stem, m.group(1)) if m else (stem, "")


def key(name: str) -> str:
    """One spelling for all spellings: no case, accents, signs or leading "The"; $ is an s. Letters of every script stay."""
    s = unicodedata.normalize("NFKD", (name or "").casefold().replace("$", "s").replace("&", " and "))
    s = "".join(c for c in s if not 0x300 <= ord(c) <= 0x36f)
    s = re.sub(r"^\s*the\s+(?=\S)", "", s)
    out = "".join(c for c in s if unicodedata.category(c)[0] in "LNM")
    return out or "".join((name or "").casefold().split())


# ── words ───────────────────────────────────────────────────────────────────
# Words that say what kind of upload it is. A group of brackets made of nothing else is no part of the title.
_TAG = set("""official offical offcial oficial officiel officielle ufficiale offizielles offizieller officieel oficjalny
oficjalne resmi audio áudio audios vidéo video vídeo videos videoclip videoclipe videoklip videó music musik musique música musica
lyric lyrics lyrical lyrique letra letras lirik liric paroles testo songtext text текст visualizer visualiser visualizador
visualizers visualisation visualization visual visuals clip clipe klip hd hq hq4k 4k 8k uhd 1080p 720p 60fps 432hz mv m/v omv gmv pv full
explicit clean dirty uncensored censored song songs single album ep stream streaming exclusive premiere pseudo animated animation
new latest original version subbed sub subs subtitled subtitulado subtitulos español english color coded eng rom han with on
screen in description and the & no copyright free download only out now prod аудио видео клип официальный официальное премьера
премьера текст 2160p quality high remastered-hd vevo release video/audio lyrics/letra letra/lyrics audio/lyrics
official-audio officialaudio officialvideo mood dance performance practice choreography fan made fanmade trailer teaser
art track cover-art official: hd: lyrics: oficjalna wersja ost""".split())
# At least one of these makes a group such words: "(The Album)" alone is a title, "(Official Album Audio)" is not.
_TAG_CORE = set("""official offical offcial oficial officiel officielle ufficiale offizielles offizieller officieel oficjalny
oficjalne resmi audio áudio video vídeo videoclip videoclipe videoklip lyric lyrics lyrical letra lirik paroles testo songtext текст
visualizer visualiser visualizador visualizers visual visuals vidéo visualisation visualization clip clipe klip hd hq 4k 8k uhd 1080p 720p 432hz mv m/v omv
gmv pv explicit clean dirty uncensored exclusive премьера аудио видео клип vevo officialaudio officialvideo official-audio""".split())
# Musical versions: they stay in the title, and two versions of a song are two songs.
_VERSION = re.compile(r"\b(re-?mix\w*|rmx|live|en vivo|ao vivo|acoustic|acústico|unplugged|a ?cappella|acapella|instrumental|karaoke|demo|"
                      r"sped[ -]?up|speed up|slowed|reverb|nightcore|cover|edit|edited|extended|rework|reimagined|remake|mashup|bootleg|flip|vip|"
                      r"club mix|radio mix|mix|version|ver|piano|orchestral|reprise|skit|session|sessions|chopped|screwed|8d|"
                      r"japanese|korean|spanish|english|female|male|part|pt|vol|interlude|intro|outro)\b", re.I)
_SAME = re.compile(r"\b(\d{4} )?(digital(ly)? )?re-?master(ed)?( \d{4})?\b|\b(album|single|original|full|explicit|clean|dirty|audio) version\b|"
                   r"\bbonus( track)?\b|\bdeluxe\b", re.I)            # these are the same song
_FEAT = re.compile(r"^(?:(?:feat|ft|featuring|with|con|avec|mit)\b\.?|w/)\s*(?=\S)", re.I)
_CREW = re.compile(r"\s+(?:prod(?:uced)?\.?(?: ?by\b)?|(?:shot|dir(?:ected)?|filmed|edited|mixed|beat) by)[\s:.@].*$", re.I)
_FEAT_OUT = re.compile(r"(?:^|[\s_)])(?:(?:feat|ft)(?:\.\s*|\s+)|featuring\s+)(?=\S)", re.I)
_PROD = re.compile(r"^(?:prod|produced|prod\.? ?by|dir|directed|shot|beat by|mixed by|music by)\b\.?", re.I)
_FROM = re.compile(r"^(?:from|off|taken from|aus|de la|du film)\b", re.I)
_TAIL = re.compile(r"(?:[\s:,/|-]+(?:%s))+[\s.!:-]*$" % "|".join(sorted((re.escape(w) for w in _TAG), key=len, reverse=True)), re.I)
_TAIL_CORE = re.compile(r"(?:official|offical|oficial|officiel|ufficiale|lyrics?|music|full|hd|hq|4k|animated|lyrical)\W+(?:\w+\W+)*?"
                        r"(?:audio|video|vídeo|visualizer|visualiser|clip|mv|m/v|song|hd|hq|4k)\b|\b(?:hq|hd|4k|m/v|mv|visualizer|visualiser|official|lyrics)\W*$",
                        re.I)
# Words that describe music and name nobody: "Some Evening - Slow Blues & Soul" is no artist and title.
_STYLE = set("""rock metal pop rap hip hop hip-hop trap drill soul funk blues jazz country folk reggae dancehall house techno trance dance
electronic edm ambient lofi lo-fi chill chillhop indie punk grunge post-grunge post-rock hardcore emo gospel worship christian r&b rnb
latin salsa bachata cumbia classical opera piano guitar violin sax saxophone instrumental beat beats type music songs song vibes vibe
mood playlist mix mixtape relaxing relax study sleep night midnight summer winter driving workout gym party sad love romantic
emotional epic cinematic southern northern western dark deep smooth soft slow heavy modern classic classics oldies vintage retro
alternative acoustic synthwave synthpop synth-pop dreampop dream shoegaze phonk amapiano afrobeat afrobeats afro kpop k-pop jpop j-pop
80s 90s 70s 60s 50s 00s 1950s 1960s 1970s 1980s 1990s 2000s style and & the of for to a in with powerful female male vocals vocal
hits best top new old school underground nwobhm ballad ballads anthem anthems christmas""".split())

_NOT_MUSIC = [(re.compile(p, re.I), w) for p, w in (
    (r"\b(predictions?|betting odds|picks and parlays)\b", "a prediction"),
    (r"\b(weather (warning|forecast|alert|update)|(tornado|storm|flood|hurricane) (warning|watch|update)|forecast)\b", "a weather report"),
    (r"\b(breaking news|news (update|today|live)|press conference|debate)\b", "news"),
    (r"\b(podcast|audiobook|audio book|interview with|full interview|episode \d+|full episode|s\d+ ?e\d+)\b", "a programme"),
    (r"\b(tutorial|how to|explained|for beginners|beginners guide|lesson \d+|step by step|walkthrough|gameplay|let'?s play|playthrough)\b", "a lesson or a game"),
    (r"\b(unboxing|product review|full review|honest review|first reaction|reacts? to|reaction video)\b", "a review"),
    (r"\b(official trailer|movie trailer|teaser trailer|behind the scenes|making of|bloopers)\b", "a trailer"),
    (r"\b(asmr|guided meditation|white noise|rain sounds|sound effects?|sleep sounds|ringtones?)\b", "sounds"),
    (r"\b(sermon|lecture|ted ?talk|stand-?up comedy|full match|match highlights|highlights? \d{4}|full fight)\b", "a talk or a match"),
)]
_SET = re.compile(r"\b(playlist|full album|album completo|mixtape \d{4}|megamix|non-?stop|dj set|live set|full set|greatest hits|best of \d{4}|"
                  r"top \d+ .*(chart|songs|hits|albums)|compilation|\d+ ?(hours?|hrs?)( of)?|mega ?mix|the best .{0,30} songs|hits \d{2,4})\b", re.I)
_BEAT = re.compile(r"\btype beat\b|\bbeat\s*(free|instrumental)\b|^\W*free\W.*\bbeat\b", re.I)

# Words of a sentence: nobody known by one song only is called so.
_SAYS = set("""i im ive ill you youre your my mine me is are am was were be been need want dont cant wont aint its lets we our us tonight
forever without about when why how what where this that if never always no not only from into ang ako ikaw ko mo ka sa ng na te quiero mi tu
tera tere teri mera mere meri main hai je ne pas moi toi ich du dich mich""".split())


def _words(text: str) -> list[str]:
    return [w.strip(".,!?:;()[]{}'\"#*|-–—/").casefold() for w in re.split(r"[\s|]+", text) if w.strip(".,!?:;()[]{}'\"#*|-–—/")]


def _is_tag(text: str) -> bool:
    """Is this nothing but "Official Music Video 2024 HD"?"""
    ws = _words(text)
    return bool(ws) and any(w in _TAG_CORE for w in ws) and all(
        w in _TAG or w.isdigit() and len(w) == 4 or all(p in _TAG for p in re.split(r"[/&+-]", w) if p) for w in ws)


def _is_style(text: str) -> bool:
    ws = [p for w in _words(text) for p in ([w] if w in _STYLE else re.split(r"[/&+]", w)) if p]
    return bool(ws) and all(w in _STYLE for w in ws)


def _latin(text: str) -> bool:
    letters = [c for c in text if c.isalpha()]
    return bool(letters) and sum(ord(c) < 0x250 for c in letters) * 2 > len(letters)


def _nameless(text: str) -> bool:
    """Nothing in it that could be a name: empty, a number, only signs."""
    return not any(c.isalpha() for c in text) and not re.fullmatch(r"\d{2,4}|[!?.$]+", text.strip())


# ── one name ────────────────────────────────────────────────────────────────
_PAIRS = {"(": ")", "[": "]", "【": "】", "{": "}", "〈": "〉", "《": "》"}
_HOLE = 0xE000                                       # a group of brackets, out of the way while the rest is taken apart


def _holes(text: str) -> tuple[str, list[str]]:
    """The outermost groups in brackets, each replaced by one sign. A bracket that is never closed goes to the end of its part."""
    out, groups, i = [], [], 0
    while i < len(text):
        c = text[i]
        if c in _PAIRS and len(groups) < 40:
            depth, j = 1, i + 1
            while j < len(text) and depth:
                depth += (text[j] == c) - (text[j] == _PAIRS[c])
                j += 1
            if depth:                                 # not closed: up to the next bar, else to the end
                k = text.find(" | ", i)
                j = k if k > 0 else len(text)
                body = text[i + 1:j]
            else:
                body = text[i + 1:j - 1]
            out.append(" " + chr(_HOLE + len(groups)) + " ")
            groups.append((c, body.strip()))
            i = j
        else:
            if c not in ")]】}〉》":
                out.append(c)
            i += 1
    return " ".join("".join(out).split()), groups


class Part:
    """One side of a name, taken apart: the bare words, the versions that belong to them, guests, and what was left out."""
    __slots__ = ("text", "bare", "feats", "extra", "tagged", "version", "other", "seen")

    def __init__(self, text: str, groups: list) -> None:
        self.feats, self.extra, self.tagged, self.version, self.other = [], [], False, [], []
        self.seen = False
        keep, words = [], []
        for piece in re.split("([%s-%s])" % (chr(_HOLE), chr(_HOLE + 63)), text):
            if len(piece) == 1 and _HOLE <= ord(piece) < _HOLE + 64:
                if ord(piece) - _HOLE < len(groups):
                    self.group(groups[ord(piece) - _HOLE], keep)
            elif piece.strip():
                keep.append(self.tail(piece.strip()))
                words.append(keep[-1])
        self.text = _tidy(" ".join(x for x in keep if x))
        self.bare = _tidy(" ".join(x for x in words if x))

    def group(self, g: tuple, keep: list) -> None:
        sign, body = g
        if not body:
            return
        if _is_tag(body):
            self.tagged = True
            self.extra.append(body)
        elif _FEAT.match(body) and not _VERSION.search(body.split(" ")[-1]):
            self.feats.append(_tidy(_FEAT.sub("", body, count=1)))
        elif _PROD.match(body):
            self.extra.append(body)
        else:
            m = re.match(r"(.*?)\s*[-/|,:]\s*([^-/|]*)$", body)          # "From the film / Official Audio", "2004 Remaster - Lyrics"
            if m and m.group(1) and _is_tag(m.group(2)):
                self.tagged = True
                self.extra.append(m.group(2))
                body = m.group(1)
            if _SAME.fullmatch(body) or _FROM.match(body):
                self.extra.append(body)
                return
            if _VERSION.search(body):
                self.version.append(body)
            else:
                self.other.append(body)
            keep.append("(" + body + ")" if sign != "[" else "[" + body + "]")

    def tail(self, piece: str) -> str:
        """Guests and "Official Video HD" that stand there without brackets."""
        first, self.seen = not self.seen, True
        piece = piece if first and piece[0] == "#" else re.sub(r"(?:(?:^|\s+)#[^\s#]+)+\s*$", "", piece)
        crew = _CREW.search(" " + piece)
        if crew:
            self.extra.append(_tidy(crew.group(0)))
            piece = (" " + piece)[:crew.start()].strip()
        m = _FEAT_OUT.search(piece)
        if m:
            rest = _TAIL.sub("", piece[m.end():]) if _TAIL_CORE.search(piece[m.end():]) else piece[m.end():]
            q = re.match(r"(.+?)\s+['\"](.+)['\"]$", rest)                 # A ft. B "Title"
            if q:
                self.feats.append(q.group(1))
                return _tidy(piece[:m.start()] + ' "' + q.group(2) + '"')
            self.feats.append(_tidy(rest))
            piece = piece[:m.start()]
        t = _TAIL.search(piece if first else " " + piece)
        if t and _TAIL_CORE.search(piece[max(0, t.start() - (not first)):]) and (piece[:t.start()].strip(" -:|") or not first):
            at = max(0, t.start() - (not first))
            self.tagged = True
            self.extra.append(piece[at:].strip(" -:|,/"))
            piece = piece[:at]
        return piece.strip()


def _tidy(text: str) -> str:
    text = " ".join(text.split()).strip(" -–—|:,~/•·_*")
    while len(text) > 2 and text[0] == text[-1] and text[0] in "\"'*" and text[0] not in text[1:-1]:
        text = text[1:-1].strip()
    return text


class Split:
    """What one name could mean: `left` and `right` of its dash (or its quotes), and how they were told apart."""
    __slots__ = ("left", "right", "how", "whole", "tagged", "after", "more")

    def __init__(self, left, right, how, whole, tagged=False, after=(), more=0) -> None:
        self.left, self.right, self.how, self.whole = left, right, how, whole
        self.tagged, self.after, self.more = tagged, list(after), more


_DASH = re.compile(r"\s+(?:--|[-–—])\s+")
_DASH_TIGHT = re.compile(r"(?<=\w)(?:[-–—]\s+|\s+[-–—])(?=[\w'\"$(])")
_NUMBER = re.compile(r"^(?:#?\d{1,3}\s*[.)]\s+|#\d{1,3}\s+|(?:track|no)\.?\s*\d{1,3}\s*[-.:]\s*|\d{1,2}\s+-\s+(?=.+\s-\s))", re.I)
_LEAD = re.compile(r"^(?:\W*(?:free|new|hot|audio|video|exclusive|premiere|премьера|wshh exclusive|official (?:audio|video)|lyrics?)\W*[:|\]\)-]+\s*)+", re.I)
_QUOTED = [re.compile(p) for p in (
    r'^(?P<a>[^"]{1,80}?)\s*"(?P<t>[^"]{1,120})"(?P<r>.*)$',
    r"^(?P<a>[^'「」『』]{1,80}?)\s*[「『](?P<t>[^「」『』]{1,120})[」』](?P<r>.*)$",
    r"^(?P<a>[^']{1,80}?)\s+'(?P<t>[^']{1,120}|[^']*\w'\w[^']*)'(?=\W|$)(?P<r>.*)$",
)]


def split(name: str) -> Split:
    """One name (a stem without its [id]) into its two sides."""
    text = plain(name)
    text = _NUMBER.sub("", text) or text
    text = _LEAD.sub("", text) or text
    holed, groups = _holes(text)
    segs = [s for s in (x.strip() for x in re.split(r"\s*\|+\s*", holed)) if s and not re.fullmatch(r"(#\S+\s*)+", s)] or [holed]
    whole = Part(holed, groups)
    at = next((i for i, s in enumerate(segs) if _DASH.search(s)), -1)
    tagged = any(Part(s, groups).tagged or _is_tag(s) for s in segs)
    if at >= 0:
        sides = [s for s in _DASH.split(segs[at]) if s.strip()]
        how = "dash" if at == 0 else "late dash"
    else:
        sides, how = [], ""
        for q in _QUOTED:                             # Artist "Title", ARTIST 'Title', Artist「Title」
            m = q.match(segs[0])
            if m and not _nameless(m["a"]):
                rest = Part(m["r"], groups)
                a, t = Part(m["a"], groups), Part(m["t"], groups)
                t.feats += rest.feats
                t.extra += rest.extra
                t.version += rest.version
                if rest.version:
                    t.text = _tidy(t.text + " " + " ".join("(%s)" % v for v in rest.version))
                return Split(a, t, "quotes", whole, tagged or rest.tagged or _is_tag(m["r"]), segs[1:], len(rest.bare.split()))
        m = _DASH_TIGHT.search(segs[0])
        if m:
            sides, how = [segs[0][:m.start()], segs[0][m.end():]], "tight dash"
        elif ": " in segs[0]:
            sides, how = segs[0].split(": ", 1), "colon"
        elif len(segs) > 1 and not _is_tag(segs[1]):
            sides, how = [segs[0], segs[1]], "bar"
        elif re.search(r"\sby\s", segs[0], re.I):
            sides, how = re.split(r"\s+by\s+", segs[0], maxsplit=1, flags=re.I), "by"
    while len(sides) > 2 and (_is_tag(sides[-1]) or _SAME.fullmatch(sides[-1]) or re.fullmatch(r"(19|20)\d\d", sides[-1])
                              or _nameless(Part(sides[-1], groups).text)):
        tagged = tagged or _is_tag(sides[-1])
        sides.pop()
    if len(sides) < 2:
        return Split(None, None, "", whole, tagged, segs[1:])
    left = Part(sides[0], groups)
    if len(sides) > 2 and key(sides[1]) == key(left.bare):       # Someone - Someone - Title
        sides.pop(1)
    right = Part(" - ".join(sides[1:]), groups)
    return Split(left, right, how, whole, tagged or left.tagged or right.tagged, segs[at + 1:] if at >= 0 else segs[2:], len(sides) - 2)


# ── all names of a library ──────────────────────────────────────────────────
_CREDIT = re.compile(r"\s*(?:,|;|&|\+|\bx\b|×|\bvs\.?(?=\s)|\bfeat\.?(?=\s)|\bft\.?(?=\s)|\bfeaturing\b|\s/\s|\band\b)\s*", re.I)


def pieces(artist: str) -> list[str]:
    """"A, B & C" -> A, B, C. "Somebody, The Second" and "Someone & The Others" stay one."""
    out: list[str] = []
    seps = _CREDIT.findall(artist)
    for i, p in enumerate(_CREDIT.split(artist)):
        p = p.strip()
        if out and i and re.match(r"(the|his|her|los|las|die|les)\b", p, re.I):
            out[-1] += (seps[i - 1] if seps[i - 1].startswith((",", " ")) else " " + seps[i - 1].strip() + " ") + p
        elif p:
            out.append(p)
    return out or [artist]


def _bare_artist(part: Part) -> str:
    """The artist as shown: "Name (이름)" is Name, "NAME (of Group)" stays whole."""
    if part.bare and part.other and all(_latin(o) != _latin(part.bare) for o in part.other):
        return part.bare
    return part.text


class Names:
    """Reads names against each other. `known`: artists nobody has to guess (tags, the artist list of the genres)."""

    def __init__(self, known=()) -> None:
        self.known = {key(k) for k in known if len(key(k)) > 1}
        self.left: dict[str, set] = defaultdict(set)      # an artist's key -> the titles it stood before
        self.right: dict[str, set] = defaultdict(set)     # the same, for what stood behind the dash
        self.solo: Counter = Counter()

    def learn(self, s: Split) -> None:
        if s.left is None or s.how not in ("dash", "quotes"):
            return
        a, t = key(_bare_artist(s.left)), key(s.right.bare)
        if not a or not t:
            return
        self.left[a].add(t)
        self.right[t].add(a)
        for p in pieces(_bare_artist(s.left)):
            k = key(p)
            if k != a:
                self.left[k].add(t)
        self.solo[a] += 1

    def weight(self, name: str) -> int:
        """How well this name is known as an artist: 9 for one from the tags, else with how many different songs it is there."""
        k = key(name)
        if k in self.known:
            return 9
        return min(8, len(self.left.get(k, ())))

    def best(self, artist: str) -> int:
        return max([self.weight(artist)] + [self.weight(p) for p in pieces(artist)])

    def credits(self, artist: str) -> list[str]:
        """The people in an artist's name, for counting and for spacing. It is only taken apart when one of the parts is
        there on its own: a band can have a comma and an "&" in its name."""
        parts = pieces(artist)
        if len(parts) < 2 or key(artist) in self.known and not any(key(p) in self.known for p in parts):
            return [artist]
        if any(key(p) in self.known or self.solo.get(key(p), 0) >= 2 for p in parts):
            return parts
        return [artist] if self.solo.get(key(artist), 0) >= 2 or not re.search(r"[,;×]|\bx\b", artist, re.I) else parts

    def read(self, s: Split) -> dict:
        """-> {artist, title, feats, extra, cert, sure, how, guess}. Not sure: artist is "" and guess says what it could be."""
        if s.left is None:
            return self._no(s, "no artist in the name")
        a, t = _bare_artist(s.left), s.right.text
        swapped = _bare_artist(s.right)
        if _nameless(a) or _nameless(s.right.bare or ""):
            return self._no(s, "one side has no name in it")
        wl, wr = self.best(a), self.best(swapped)
        cert, back = self._weigh(s, a, swapped, wl, wr)
        if back:
            a, t = swapped, s.left.text
        got = {"artist": a, "title": t, "feats": [f for f in dict.fromkeys(s.left.feats + s.right.feats) if f],
               "extra": list(dict.fromkeys(s.left.extra + s.right.extra)), "cert": round(cert, 2), "how": s.how + (", turned" if back else "")}
        if cert >= SURE:
            return {**got, "sure": True, "guess": None}
        return {**self._no(s, "not certain which is the artist" if wl == wr else "too little to go by"),
                "cert": got["cert"], "how": got["how"], "guess": [a, t]}

    def _no(self, s: Split, why: str) -> dict:
        return {"artist": "", "title": s.whole.text, "feats": s.whole.feats, "extra": s.whole.extra, "cert": 0.0, "sure": False,
                "how": "", "guess": None, "why": why}

    def _weigh(self, s: Split, a: str, b: str, wl: int, wr: int) -> tuple[float, bool]:
        """(how certain, turned round?)"""
        ka, kb = key(a), key(b)
        before, behind = len(self.right.get(ka, ())), len(self.right.get(kb, ()))      # as a title of so many different people
        titled = before >= 2 and wl < 9 and before >= len(self.left.get(ka, ()))
        if (_is_style(s.right.text) or _is_style(a)) and wl < 3 or _is_tag(a) or _is_tag(s.right.text) or _is_tag(s.right.bare):
            return 0.3, False
        if any(rx.search(s.whole.text) for rx, _ in _NOT_MUSIC) and not s.tagged and wl < 9:
            return 0.3, False
        if s.how == "dash":
            label = s.left.tagged or bool(s.left.version)         # "Title (Official Audio) - Artist": the label stands with the title
            if label and wl < 3 and (wr >= 3 or s.left.tagged):
                return (0.93 if wr >= 2 or len(pieces(b)) < 4 and not s.more else 0.6), True
            if label and not s.tagged and wl < 9:         # known by a few songs, and yet the label stands with it: could be either
                return 0.6, False
            if wr >= 9 and wl <= 1 and len(kb) > 3 and len(self.left.get(kb, ())) >= 2 and self.solo.get(ka, 0) < 2 and len(pieces(b)) <= 4:
                return (0.92 if len(a.split()) > 1 or self.weight(b) >= 9 and len(kb) > 6 else 0.7), True
        if s.how in ("dash", "quotes"):
            if wl >= 9:                                   # both known: the left one sings, the right one is the title
                if wr < 9:
                    return 0.98, False
                return (0.95 if self.solo.get(ka, 0) >= 2 or len(self.left.get(ka, ())) > len(self.left.get(kb, ())) else 0.7), False
            if wl >= 3 and not titled:
                return (0.96 if not s.more else 0.92), False
            if wr >= 9 or titled or wr > wl or s.more:
                return 0.6, False
            if behind >= 2 and not self._spread(kb):      # the one name behind several titles: is it the artist?
                return 0.6, False
            if self._sentence(a) or len(a.split()) > (9 if len(pieces(a)) > 1 else 6) or len(pieces(b)) > len(pieces(a)) and re.search(r",| x ", b):
                return 0.7, False
            if s.after and not all(_is_tag(x) or _PROD.match(x) for x in s.after):
                return (0.9 if wl == 2 and s.tagged else 0.75), False
            if s.tagged:
                return (0.94 if wl == 2 else 0.9), False
            return (0.9 if wl == 2 else 0.75), False
        if wl >= 9 and wr < 3 and s.how in ("late dash", "tight dash", "colon"):
            return 0.94, False
        if wl >= 3 and wr < 2 and s.how in ("late dash", "tight dash") and not s.more:
            return 0.92, False
        if s.how in ("by", "bar") and self.weight(b) >= 9 and wl < 3 and len(kb) > 3 and not re.search(r"\sby\s", a):
            return 0.92, True
        return 0.5, s.how == "by"

    def _spread(self, kb: str) -> bool:
        """Is what stands behind the dash a title that several known people sing?"""
        return any(len(self.left.get(x, ())) >= 3 or x in self.known for x in self.right[kb])

    @staticmethod
    def _sentence(a: str) -> bool:
        """"I Want You Here" stands on the left and is no person."""
        return any(w in _SAYS for w in re.split(r"[\s,!?]+", a.casefold().replace("'", "")))


# ── is it music ─────────────────────────────────────────────────────────────
SHORT, LONG = 60, 720           # seconds: less is an intro or a clip, more is an album or a set


def kind(s: Split, got: dict, name: str, secs: float) -> tuple[str, str]:
    """("song", "") or what else it looks like and why: "other" (no music), "unclear", "set" (many songs in one), "beat", "short", "long".
    A length nobody has read yet (0) is no reason."""
    text = plain(name)
    if 0 < secs < SHORT:
        return "short", f"only {round(secs)} seconds long"
    if secs > LONG:
        return "long", f"{round(secs / 60)} minutes long"
    if _BEAT.search(text):
        return "beat", "a beat without a singer"
    musical = s.tagged or bool(got["feats"])
    if not (musical and got["sure"]):
        for rx, what in _NOT_MUSIC:
            m = rx.search(text)
            if m and not (musical and what in ("news", "a trailer")):
                return "other", f"looks like {what} (“{m.group(0)}”)"
        m = _SET.search(text)
        if m and not got["sure"]:
            return "set", f"looks like many songs in one (“{m.group(0).strip()}”)"
        if (s.how in ("", "by", "colon") and not musical and len(_words(text)) >= 9
                and sum(w in _STYLE for w in _words(text)) < 2 and not re.search(r"\b(song|songs|music|remix|cover|live)\b", text, re.I)):
            return "unclear", "a long sentence without an artist: it may be no music"
    return "song", ""


def song_keys(title: str) -> tuple[str, str]:
    """(the song, the song with its version): two files with the same second key are doubles, two with the same first one
    are versions of one song and never stand in the same mix."""
    holed, groups = _holes(plain(title))
    p = Part(holed, groups)
    base = key(p.bare) or key(p.text)
    marks = sorted({key(v) for v in p.version if not _SAME.fullmatch(v)})
    return base, "|".join([base] + marks)
