"""aud-B6: Start's Disks tile opens Settings > Drives, not gnome-disks."""
import pathlib, re

ROOT = pathlib.Path(__file__).resolve().parent.parent


def test_disks_tile_opens_settings_drives():
    src = (ROOT / "Launcher.qml").read_text()
    m = re.search(r'name: qsTr\("Disks"\)[^\n]*exec: "([^"]+)"', src)
    assert m, "Disks tile missing"
    assert m.group(1) == "@settings:drives"
    assert "gnome-disks\"" not in src.split('qsTr("Disks")')[1].split("\n")[0]


def test_drives_page_key_exists():
    cat = (ROOT / "SettingsCatalog.qml").read_text()
    assert re.search(r'key: "drives"[^}]*page: "SetPageDrives.qml"', cat, re.S)


if __name__ == "__main__":
    test_disks_tile_opens_settings_drives(); test_drives_page_key_exists(); print("ok")
