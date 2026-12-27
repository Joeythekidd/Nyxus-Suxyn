import importlib.util, pathlib

spec = importlib.util.spec_from_file_location("sio", pathlib.Path(__file__).resolve().parent.parent / "settings-io.py")
sio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sio)

IDS = ["com.mitchellh.ghostty.desktop", "nyxus-terminal.desktop"]


def test_round_trip_terminal():
    original = sio.group_value(IDS, "nyxus-terminal.desktop", ["com.mitchellh.ghostty.desktop"])
    assert original == "nyxus-terminal.desktop"
    # another app becomes the default: the Ghostty option must still give the original entry
    away = sio.group_value(IDS, "org.other.term.desktop", ["com.mitchellh.ghostty.desktop"])
    assert away == original
    # and after switching back the current one is that same entry
    assert sio.group_value(IDS, away, []) == original


def test_no_own_entry_unchanged():
    assert sio.group_value(["b.desktop", "a.desktop"], "x.desktop", ["b.desktop"]) == "b.desktop"
    assert sio.group_value(["b.desktop", "a.desktop"], "a.desktop", []) == "a.desktop"


if __name__ == "__main__":
    test_round_trip_terminal(); test_no_own_entry_unchanged(); print("ok")
