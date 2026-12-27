// PAGE LOADER (settings-freeze-1212, 2026-12-12). A Loader for one page of an app: the page is built a few ms per frame, on the
// frame clock (BuildPace), so switching to it never holds the rest of the shell still. Use it exactly like a Loader.
import QtQuick

Loader {
    id: pl
    asynchronous: true
    property int seedPass: 0                // 1 = MbPool seeds the page as if this Loader were not there (the page used to stand here)
    property BuildPace pace: BuildPace { on: pl.status === Loader.Loading }
}
