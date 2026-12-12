#!/usr/bin/env python3
"""m-17: the Privacy switch `music_metadata_lookups` really stops media-io's iTunes / MusicBrainz requests.
Scratch HOME + a local network stub (the lookups are redirected to 127.0.0.1 by patching urlopen in-process
and counting calls); never touches the real HOME or the internet."""
import importlib.util, json, os, sys, tempfile, pathlib
here = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1
with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR") or os.path.expanduser("~/.nyxus/agent-state/scratch")) as h:
    os.environ["HOME"] = h; os.environ.pop("XDG_CONFIG_HOME", None)
    for v in ("XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME"): os.environ.pop(v, None)
    spec = importlib.util.spec_from_file_location("mio", here / "media-io.py")
    m = importlib.util.module_from_spec(spec); sys.argv = ["media-io.py", "list"]; spec.loader.exec_module(m)
    import urllib.request, io
    calls = []
    class Resp(io.BytesIO):
        def __enter__(self): return self
        def __exit__(self, *a): pass
    def fake(req, timeout=0):
        url = req.full_url if hasattr(req, "full_url") else str(req)
        calls.append(url)
        if "itunes" in url:
            return Resp(json.dumps({"results": [{"artistName": "Foo", "primaryGenreName": "Rock"}]}).encode())
        return Resp(json.dumps({"artists": []}).encode())
    urllib.request.urlopen = fake
    cfgdir = pathlib.Path(h, ".config/nyxus"); cfgdir.mkdir(parents=True)
    sf = cfgdir / "settings.json"
    # default (key absent): lookups happen
    ok(m._lookups_on() is True, "key absent -> lookups on (existing behaviour)")
    m._itunes_artist_genre("Foo"); ok(any("itunes" in c for c in calls), "default: iTunes request made (stub)")
    # switch OFF: zero requests from every path
    sf.write_text(json.dumps({"music_metadata_lookups": False}))
    ok(m._lookups_on() is False, "explicit false -> off")
    calls.clear()
    ok(m._itunes_artist_genre("Foo") == "", "off: iTunes returns empty")
    ok(m._mb_artist_genre("Foo") == "", "off: MusicBrainz returns empty")
    import contextlib
    buf = io.StringIO()
    sys.argv = ["media-io.py", "genre-fetch"]
    with contextlib.redirect_stdout(buf):
        m.cmd_genre_fetch()
    out = json.loads(buf.getvalue())
    ok(out.get("off") is True and out.get("asked") == 0, "off: genre-fetch short-circuits " + buf.getvalue()[:80])
    ok(calls == [], "off: ZERO network requests in total -> %r" % calls)
    cache = [p for p in pathlib.Path(h).rglob("*") if p.is_file() and "genre" in p.name.lower()]
    ok(cache == [], "off: no genre cache written (no '' misses cached) -> %r" % cache)
    sf.write_text(json.dumps({"music_metadata_lookups": True}))
    ok(m._lookups_on() is True, "explicit true -> on")
    sf.write_text("{ not json")
    ok(m._lookups_on() is True, "unreadable file -> default on")
sys.exit(1 if bad else 0)
