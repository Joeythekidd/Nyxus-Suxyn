# Making an app open faster

An opened app is built in the background, a third of each frame, so nothing else on screen stands still (`quickshell/AppSlot.qml`).
Everything declared in the app is built in that third, seen or not, and whatever is left after 1.5 seconds is made in one go. An app
full of closed sheets therefore stands half empty for a while and then holds the whole desktop still for a moment.

**So leave out what need not be there first, and ask `AppPolicy.fill` for it** (T-0304). It adds the parts once the window is whole,
about half of each frame at a time, and nothing runs once they are all in.

```qml
QtObject {
    id: dayPace
    property int up: 0                        // how many parts may be there; AppPolicy counts it up
    property bool all: false                  // true for good once they all are
    readonly property var host: win           // the app: nothing before it is whole
    readonly property int to: 42              // how many parts
    readonly property int rank: 1             // lowest first: what people look at before what they do not
    Component.onCompleted: AppPolicy.fill(dayPace)
}
Repeater {
    model: 42
    Loader {                                  // the place is there from the first frame, so nothing moves
        id: spot
        required property int index
        readonly property int seedPass: 1     // MbPool: the part stands where this Loader stands
        active: dayPace.all || dayPace.up > spot.index
        sourceComponent: Day { index: spot.index }
    }
}
```

A closed sheet or a page nobody looks at goes into a `Late` (`LateSheet` in `quickshell/CalendarApp.qml`; the same block stands in
Hardware, Weather, Condition, Mail and Viewer): it comes in last, and at once if somebody asks for it sooner.

```qml
Late { id: helpLate; place: 6; want: win.helpOn; anchors.fill: parent; z: 1000; sourceComponent: ViewerHelp {
    shown: helpLate.up                        // not win.helpOn: `up` rises when the sheet is there, so it opens as it always did
} }
```

- `place` is its turn, 1 to `latePace.to`. One at a time: `latePace.busy` holds the next one back until this one is there.
  Without a `place` it is made only when it is asked for (Photos' clip player, which is a media engine of its own).
- Code outside cannot use an id that is inside. It asks a typed property (`readonly property HwFans fansPage: fansLate.item as HwFans`),
  which is null until the page is there; a page that comes later has to take what it missed (`onFansPageChanged`).
- Code that needs the part in the next line calls `now()` first (`printer().open(…)` in Mail and Viewer).

Four things that went wrong while this was made:

- **Never give a Repeater a growing number as its model** (`model: dayPace.up`). Qt throws every row away and builds them all again at
  each step: 42 days became 903.
- **Never grow a `ListModel` from `up`**: the shell crashed at every start (Quickshell 0.3.2, Qt 6.12.1; the cause was not looked into).
- **Never give a Repeater a list that is new with every answer** (`model: win.boards`). The six boards of Condition were thrown away and
  made again each time one of its eight checks began or ended. Give it the number and let each row read its own entry.
- **Never let the size of a part depend on how many are there.** A grid that is laid out by its rows changes its own height with each.

## Measured

Calendar, in a sealed session on a laptop (Ryzen 7 260, software drawing, 60 Hz), old and new side by side, three openings each,
every one built anew:

| | before | after |
|---|---|---|
| click to the complete month, at rest (median) | 2.60 s | 0.95 s |
| the same with 16 busy workers (two openings, one version after the other) | 3.74 s | 1.97 s |
| longest standstill of the shell while it opens, at rest | 0.52 to 0.69 s | 0.14 to 0.22 s |
| the year view, first time (one try) | 3.56 s | 1.61 s |

The finished picture is the same: of 13 views and sheets, every one differs from the old one by no more than two runs of the old one do
from each other, except the week (0.04 %) and the year, which was still coming in on both sides when its picture was taken; the finished year was compared at a quarter of its size.

The five that followed (Hardware, Condition, Mail, Photos, Weather), same session and method, three openings each (Mail: five), median:

| click to the finished window, at rest | before | after |
|---|---|---|
| Condition | 2.85 s | 0.66 s |
| Hardware | 2.10 s | 0.92 s |
| Mail (no account: until its set-up sheet stands) | 2.21 s | 1.53 s |
| Weather | 0.98 s | 0.54 s |
| Photos | 0.67 s | 0.63 s |

With 16 busy workers (two openings each, one version after the other) the finished window took: Condition 3.06 → 2.04 s, Hardware
2.81 → 2.17 s, Weather 2.74 → 1.57 s, Photos 2.44 → 1.68 s. Mail's empty window came after 0.63 instead of 1.13 s; when it was finished
could not be compared there (the old version's set-up sheet was not up when the pictures ended, after 4.5 s). The empty window itself came sooner in all five.

Every page and sheet of the five was opened in the old and the new version, some of them asked for while the window was still coming up,
and the pictures were compared: they are the same except for live readings and the moving sky. A page that is looked at for the first time
is there as soon as before. New in the log: Hardware's pages can say "Detected recursive rearrange" once when they are first shown. Their
number of columns depends on their own width, and now they get both at the same moment; the finished pages are the same.

Mail's helper (`mail-io.py`) is a process of its own for each question, one after the other, and that is what Mail still waits for. So it
asks for the accounts first. Do not show the set-up sheet before that answer is there: when it comes, it would open the sheet again for
somebody who had just closed it (tests/test_audit_pack_data_safety.py waits for the same moment).
