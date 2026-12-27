# A clip of the December 2026 show page (archived 2026-12-26)

The front page was made anew for version 2.0 and no longer shows this clip. The hour in the app Clock blinks in it while the
slider is dragged; it is to be taken again when that is put right.

Nothing was deleted. The file was moved here with `git mv`, so `git log --follow` still shows its history. Task T-0271, 2026-12-26.

| File | Bytes | SHA-256 |
|---|---|---|
| `docs/assets/clip-centerpiece.mp4` | 370929 | `0e874fff2c20daf8b3ba34af5cdd7da994b09c861db4494bb0c00dc0b8bd9e85` |

## Putting it back

    docs/history/show-page-2026-12/restore.sh            # shows what it would do, changes nothing
    docs/history/show-page-2026-12/restore.sh --check    # compares the file with the list above
    docs/history/show-page-2026-12/restore.sh --apply    # moves it back with git mv
