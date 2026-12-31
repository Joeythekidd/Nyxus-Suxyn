# Phone Organizer

Copies the photos and videos on your iPhone, Android phone, camera or memory card into dated folders on this computer.

- **It only copies.** Nothing on the phone is deleted, renamed or changed.
- **You see it first.** A scan shows how many photos, videos and screenshots are new, how big they are and which years they
  come from, before anything is copied.
- **No duplicates.** Plug the same phone in next month and only the new pictures are copied.
- **Every import can be undone.** Undo moves that import's copies to the Trash.

Files land here:

```
~/Pictures/Phone Imports/
  2026/
    2026-07/
      Photos/        IMG_4021.HEIC, IMG_4021.MOV (the moving half of a Live Photo)
      Videos/        IMG_4030.MOV
      Screenshots/   IMG_4044.PNG
```

## In Settings

Open **Settings ▸ Phone** and press **Organize photos** (or **Organize…** under **Photos and videos**). Every phone has an Organize button — iPhone, Android phone, camera or memory card, and **Browse files** on an iPhone opens the same sheet too. The sheet opens on **Organize photos**.

1. Your phone is shown on the left. It is scanned as soon as it is ready.
2. **Into** shows where the copies go. **Change…** picks another folder, and the choice is remembered.
3. Check the numbers, then press **Import**.
4. You can close the window while it copies. Keep the phone plugged in.

**Undo last import** is at the bottom left. It asks for a second click.

**From a folder…** imports from any folder instead: a camera card, a mounted phone, or an old backup.

## Connecting an iPhone

1. Plug it in with a USB cable and unlock it.
2. Tap **Trust** when it asks **Trust This Computer?** and enter your passcode.
3. Leave it unlocked until the scan has started.

The iPhone is opened through `ifuse` when that is installed (always read-only), otherwise through the desktop's own iPhone
support (`gvfs-afc`), which Nyxus includes.

If **iCloud Photos ▸ Optimize iPhone Storage** is on, some originals are only in iCloud. Those are not on the phone, so they
can't be copied over the cable. Choose **Download and Keep Originals** on the phone first if you want them all.

## Connecting an Android phone

1. Plug it in with a USB cable that carries data (some only charge) and unlock it.
2. Pull down the notifications and tap the USB one ("Charging this device via USB").
3. Choose **File transfer** (some phones say **MTP** or **Transfer files**).

The folders `DCIM`, `Pictures` and `Movies` are read, on the phone and on its memory card. If USB debugging is on and this
computer is allowed, the phone also works over `adb` without File transfer.

## Command line

```sh
nyxus-phone-organizer devices                  # what is connected
nyxus-phone-organizer scan                     # look only
nyxus-phone-organizer import --apply           # copy what is new
nyxus-phone-organizer history                  # the imports so far
nyxus-phone-organizer undo --last              # take the newest one back
```

`import` without `--apply` only looks, the same as `scan`.

| Option | What it does |
| --- | --- |
| `--device ID` | which device, when more than one is connected (IDs are in `devices`) |
| `--source DIR` | import from a folder instead of a device |
| `--dest DIR` | where the copies go; give it to `history` and `undo --last` as well |
| `--layout TEXT` | the folders below that, from `{year}` `{month}` `{day}` `{kind}` `{device}` |
| `--rehash` | read every file again instead of recognising it by path, size and time |
| `--dry-run` | look only, for `import` and for `undo` |
| `--json` | one JSON object, for scripts; with `--list` it names every file |
| `--json-progress` | one JSON line per step while it works |

Examples:

```sh
nyxus-phone-organizer scan --source /run/media/$USER/EOS_DIGITAL
nyxus-phone-organizer import --apply --dest ~/Pictures/Family --layout "{year}/{kind}"
```

Exit codes: `0` fine, `1` it did not work, `2` wrong use, `3` finished but some files could not be copied, `130` stopped.

## How it decides

**The date** comes from the picture itself (EXIF, or Apple's date in a video), then from the file name
(`IMG_20240131_101500.jpg`, `PXL_…`, `VID_…`, `Screenshot_…`), then from the video's own clock, then from the file's time. A
file with no believable date goes to `Undated/`.

**A duplicate** is a file whose contents are the same (SHA-256), whatever it is called. Pictures you already had in the
destination count too. A file that came from the same phone before, with the same path, size and time, is recognised without
reading it again.

**The same name with other contents** never overwrites anything: the new file becomes `IMG_0001-1.JPG`.

**Every copy** is read back from the disk and compared with what came off the phone.

Files that are not photos or videos, such as the `.AAE` notes an iPhone keeps next to edited pictures, are left out and
counted in the scan. The edited picture itself is copied when the phone stores it as a file (`IMG_E….HEIC`).

## Undo

Each import writes a list of its files to `.manifests/import-<date>-<time>.tsv` in the destination.
`nyxus-phone-organizer undo <that file>` takes back exactly that import:

- The copies go to the Trash. On a drive that has no Trash they go to `.nyxus-undone/` in the destination.
- A file you changed since the import stays where it is.
- Folders the import made are removed when they are empty.

An import that was stopped, or cut short by a pulled cable or a power cut, can be undone too. To finish it instead, import
again: what is already here is skipped.

The destination also holds `.nyxus-phone-organizer.db`, which remembers what was imported. If it is lost, nothing breaks:
files are compared directly and the next import takes longer.

## When something is wrong

| You see | Do this |
| --- | --- |
| The phone does not show up | Use another cable or port; unlock the phone |
| Locked | Unlock the phone and look again |
| Unlock it and tap Trust | Tap **Trust** on the iPhone. If it never asks, unplug it and plug it in again |
| Charging only | Choose **File transfer** in the phone's USB notification |
| No camera folder is visible | Unlock the phone, choose File transfer, look again |
| Not enough room | Pick another destination, or free some space |
| The drive is not connected or not unlocked | Connect or unlock the drive that folder is on |
