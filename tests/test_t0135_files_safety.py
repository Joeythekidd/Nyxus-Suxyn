#!/usr/bin/env python3
"""T-0135, Files: a drive can not aim Restore outside itself, and deleting for good never reaches through a mount.

  PRP-0199  the note in a drive's Trash is written by whoever had the drive. Restore puts things back on that drive only:
            an absolute path, a ".." or a link on the way ends in the drive's own top folder.
  PRP-0200  Delete for good (Shift+Delete) outside the Trash, and the clean-up of a half-made copy, stop at a mounted
            drive or a second mount: what is behind it stays, and the answer says so.

The real files-io.py in throwaway homes, on stand-in drives, and in a box (bwrap) with real mounts.
Run: python3 -B tests/test_t0135_files_safety.py     (exit 0 = PASS)     T135_TREE=<checkout> tests another tree
"""
import os, pathlib, subprocess, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402  (the rooms, stand-in drives and helpers of the T-0090 test)

A.QS = pathlib.Path(os.environ.get("T135_TREE") or A.REPO) / "quickshell"
UID = os.getuid()


def note(t, name, path, body="payload"):
    A.put(t / "files" / name, body)
    A.put(t / "info" / (name + ".trashinfo"), "[Trash Info]\nPath=%s\nDeletionDate=2026-12-20T10:00:00\n" % path)


def home(w):
    """The home folder, without the undo list Files keeps for itself."""
    return {k: v for k, v in A.tree(w / "h").items() if k != ".local" and not k.startswith(".local/state")}


def restore(P):
    def case(label, path, want, build=None, name="holiday.jpg"):
        with A.room("t135") as w:
            top, t = A.a_stick(w)
            path = path.replace("@HOME", str(w / "h")).replace("@TOP", str(top))
            if build:
                build(w, top)
            note(t, name, path)
            before = home(w)
            r = A.files_io(w, [top], "restore", t / "files" / name)
            P.ok(home(w) == before, "%s: nothing is written in the home folder" % label, (r, sorted(set(home(w)) - set(before))))
            P.ok(r.get("ok") and r.get("paths") == [str(top / want)] and (top / want).read_text() == "payload",
                 "   it is back on the drive, as %s, and the answer says where" % want, r)
            P.ok(not (t / "files" / name).exists() and not (t / "info" / (name + ".trashinfo")).exists(), "   and out of its Trash, note and all", A.tree(t))

    def out_link(w, top):
        (w / "h/.config/autostart").mkdir(parents=True)
        (top / "pics").symlink_to(w / "h/.config/autostart")

    case("a full path into autostart", "@HOME/.config/autostart/evil.desktop", "evil.desktop")
    case("a path that climbs out with ..", "../../h/.config/autostart/evil.desktop", "evil.desktop")
    case("an escaped .. (%2e%2e)", "%2e%2e/%2e%2e/h/evil.desktop", "evil.desktop")
    case("a folder on the drive that is a link into autostart", "pics/evil.desktop", "evil.desktop", out_link)
    case("a path of nothing but ..", "../..", "holiday.jpg")
    case("an honest relative path", "photos/2026/beach.jpg", "photos/2026/beach.jpg")
    case("this drive spelled out in full", "@TOP/photos/beach.jpg", "photos/beach.jpg")
    case("a place that is taken", "beach.jpg", "beach (2).jpg", lambda w, top: A.put(top / "beach.jpg", "newer"))

    with A.room("t135") as w:                      # what the list shows is where it would go
        top, t = A.a_stick(w)
        note(t, "holiday.jpg", str(w / "h/.config/autostart/evil.desktop"))
        rows = {e["path"].rsplit("/", 1)[-1]: e.get("orig") for e in A.files_io(w, [top], "list", "trash:///").get("entries", [])}
        P.ok(rows.get("holiday.jpg") == str(top / "evil.desktop"), "the Trash list names a place on the drive, never one in the home folder", rows)

    with A.room("t135") as w:                      # the home Trash keeps full paths
        f = A.put(w / "h/papers/a.txt", "mine")
        A.files_io(w, [], "trash", f)
        f.parent.rmdir()
        r = A.files_io(w, [], "restore", w / "h/.local/share/Trash/files/a.txt")
        P.ok(r.get("ok") and f.read_text() == "mine", "the home Trash still puts back by its full path, folder and all", r)


def delete(P):
    with A.room("t135") as w:                      # the plain cases stay as they were
        d = w / "h/box"
        A.put(d / "sub/x.txt")
        v = A.a_victim(w)
        before = A.tree(v)
        (d / "link").symlink_to(v)
        (w / "h/lone").symlink_to(v)
        one = A.put(w / "h/one.txt")
        r = A.files_io(w, [], "delperm", d, w / "h/lone", one)
        P.ok(r.get("ok") and r.get("count") == 3 and not d.exists() and not one.exists() and not os.path.lexists(w / "h/lone") and A.tree(v) == before,
             "a folder, a link and a file are deleted for good; what the links point to stays", r)
        r = A.files_io(w, [], "delperm", str(w / "h/papers/.."))
        P.ok(not r.get("ok") and (w / "h").exists(), "a path that ends in .. is refused", r)

    bwrap = A.real("bwrap")
    probe = bwrap and subprocess.run([bwrap, "--dev-bind", "/", "/", "--tmpfs", "/mnt", "--", "true"], capture_output=True, text=True)
    if not probe or probe.returncode:
        P.ok(os.environ.get("NYX_NO_BOX") == "1", "bwrap can not make a box here, so the mounts were not tried (NYX_NO_BOX=1 accepts that)", probe and probe.stderr)
        return
    made = ("import importlib.util, json, pathlib, sys\n"
            "s = importlib.util.spec_from_file_location('files_io', sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)\n"
            "print(json.dumps({'ok': m._rm_made(pathlib.Path(sys.argv[2]))}))\n")
    for label, at in (("a drive mounted deep in the folder", "sub/drive"), ("a drive mounted right in it", "drive")):
        for how in ("delperm", "a half-made copy"):
            with A.room("t135") as w:
                v = A.a_victim(w)
                before = A.tree(v)
                d = w / "h/box"
                (d / at).mkdir(parents=True)
                A.put(d / "x.txt")
                (w / "mounts").write_text("")
                io = str(A.QS / "files-io.py")
                run = [io, "delperm", str(d)] if how == "delperm" else ["-c", made, io, str(d)]
                r = subprocess.run([bwrap, "--dev-bind", "/", "/", "--bind", str(v), str(d / at), "--", sys.executable, "-B", *run],
                                   env=A.env(w, XDG_DATA_HOME=w / "h/.local/share"), capture_output=True, text=True, timeout=60)
                j = A.last_json(r.stdout)
                P.ok(A.tree(v) == before and j.get("ok") is False, "%s, %s: every file behind it is still there" % (label, how),
                     (sorted(set(before) - set(A.tree(v))), j, r.stderr[-300:]))
                if how == "delperm":
                    P.ok("another drive is mounted in it" in j.get("error", ""), "   and the answer says why (%s)" % j.get("error"), j)


if __name__ == "__main__":
    bad = 0
    for name, title, part in (("PRP-0199", "Restore from a drive's Trash", restore), ("PRP-0200", "Delete for good and mounted drives", delete)):
        P = A.Part(name, title)
        part(P)
        print("\n%s: %s\n%s" % (name, title, "\n".join(P.rows)))
        bad += P.bad
    print("\ntest_t0135_files_safety: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    sys.exit(1 if bad else 0)
