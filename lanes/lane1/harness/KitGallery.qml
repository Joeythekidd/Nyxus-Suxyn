// KitGallery - HARNESS ONLY (lane 1). Every shared control in every state it can be put in by a
// property, on the approved glass, in the look the harness runs (render ice AND magma). States that
// need a pointer or the keyboard (hover, pressed, focus ring, open menu) are shown on the items named
// "(hover)" / "(focus)" / "(open)", which the Timer puts in that state for the picture.
import QtQuick
import QtQuick.Layouts
import QtTest

PreviewKit {
    id: kit
    name: "KitGallery - the shared controls, every state"
    StandInWindow {}
    component H: Text { color: Theme.textMuted; font.family: Theme.fNum; font.pixelSize: Theme.tLabel; font.letterSpacing: Theme.trackLabel }
    component C: Text { color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
    TestCase { id: tc; name: "kitgallery"; when: false }

    // ── left: the glass and the rows ─────────────────────────────────────
    Item {
        id: left; x: 24; y: 16; width: 700; height: 970
        Column {
            width: parent.width; spacing: Theme.s4
            H { text: "GLASS  ·  StartSlab level 1 · level 2 · lifted (hover light) · no floor (desktop)" }
            Row { spacing: Theme.s4
                StartSlab { width: 164; height: 56; cornerRadius: Theme.r2; level: 1; floorOn: true; ground: Theme.elevated }
                StartSlab { width: 164; height: 56; cornerRadius: Theme.r2; level: 2; floorOn: true; ground: Theme.elevated }
                StartSlab { width: 164; height: 56; cornerRadius: Theme.r2; level: 1; floorOn: true; lifted: true; ground: Theme.elevated }
                StartSlab { width: 164; height: 56; cornerRadius: Theme.r3; level: 1; floorOn: false } }
            SetCard {
                width: parent.width
                heading: "Section header"; summary: "2 connected"; summaryTone: "ok"
                SetRow { title: "A title-only row" }
                SetRow { title: "A row with a caption"; sub: "One plain line under the title"; valueText: "52%" }
                SetRow { id: navRow; title: "Navigates"; sub: "Tab reaches it; Enter opens it"; navigates: true }
                SetRow { id: hovRow; title: "Navigates, HOVERED"; sub: "lit while the pointer is on it"; navigates: true; chip: "On"; chipTone: "ok" }
                SetRow { title: "Storage"; sub: "496 of 953 GiB used"; meter: 0.52; valueText: "52%"; navigates: true }
                SetRow { title: "With a switch"; sub: "Night light"; SetSwitch { checked: true } }
                SetRow { title: "With a value pill"; SetChoice { options: [ { value: "a", label: "Automatic" }, { value: "b", label: "Manual" },
                    { value: "c", label: "Off" }, { value: "d", label: "Scheduled" }, { value: "e", label: "Sunset" } ]; value: "a"; segmentLimit: 3 } }
                SetRow { title: "With a button"; sub: "a command, not a place"; SetButton { text: "Scan again"; icon: "refresh" } }
                SetRow { title: "Account"; sub: "Local account · Administrator"; navigates: true
                    lead: SetAvatar { anchors.centerIn: parent; size: 32; initials: "JG" } }
            }
            H { text: "CHIPS  ·  ok · warn · hot · dim" }
            Row { spacing: Theme.s4
                SetChip { text: "Connected"; tone: "ok" } SetChip { text: "1 of 3 on"; tone: "warn" }
                SetChip { text: "Blocked"; tone: "hot" } SetChip { text: "12"; tone: "dim" } }
            H { text: "BANNER / EMPTY" }
            SetBanner { width: parent.width; kind: "warn"; text: "Firewall is off: inbound connections are open" }
            SetBanner { width: parent.width; kind: "error"; text: "The last backup failed" }
        }
    }
    // ── right: the controls ──────────────────────────────────────────────
    // the controls sit on the approved glass, as they do in Settings
    StartSlab { x: 744; y: 8; width: 848; height: 980; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.surface }
    Item {
        id: right; x: 760; y: 16; width: 816; height: 970
        Column {
            width: parent.width; spacing: Theme.s4
            H { text: "SEGMENTED PILL  ·  chosen first · chosen last · chosen first" }
            Row { spacing: Theme.s6
                SetChoice { options: [ { value: "60", label: "60 Hz" }, { value: "144", label: "144 Hz" } ]; value: "60" }
                SetChoice { options: [ { value: "s", label: "Small" }, { value: "m", label: "Medium" }, { value: "l", label: "Large" } ]; value: "l" }
                SetChoice { id: segFocus; options: [ { value: "d", label: "Dark" }, { value: "l", label: "Light" }, { value: "a", label: "Auto" } ]; value: "d" } }
            H { text: "VALUE PILL  ·  rest · OPEN (its list, keyboard highlight on the current value)" }
            Row { spacing: Theme.s6
                SetChoice { options: [ "English", "Deutsch", "Français", "Español", "Polski" ]; value: "English"; segmentLimit: 3 }
                SetChoice { id: valOpen; options: [ "UTC", "Europe/Warsaw", "America/Detroit", "Asia/Tokyo", "Australia/Perth" ]; value: "America/Detroit"; segmentLimit: 3 } }
            H { text: "SWITCH  ·  off · on · on" }
            Row { spacing: Theme.s8
                SetSwitch { checked: false } SetSwitch { checked: true } SetSwitch { id: swFocus; checked: true } }
            H { text: "SLIDER  ·  low · mid (suffix) · full · 70 %" }
            Column { spacing: Theme.s4
                SetSlider { width: 360; value: 0.1 } SetSlider { width: 360; value: 0.5; suffix: " %" }
                SetSlider { width: 360; value: 1.0 } SetSlider { id: sldFocus; width: 360; value: 0.7 } }
            H { text: "TEXT FIELD  ·  placeholder · text · numeric · invalid · text" }
            Column { spacing: Theme.s4
                SetField { width: 360; placeholder: "Computer name" }
                SetField { width: 360; text: "nyx-cosmic" }
                SetField { width: 360; text: "8080"; numeric: true }
                SetField { width: 360; text: "not an address"; invalid: true }
                SetField { id: fldFocus; width: 360; text: "typing here" } }
            H { text: "BUTTONS  ·  plain · main · ghost · small · with glyph · busy · done" }
            Row { spacing: Theme.s4
                SetButton { text: "Apply" } SetButton { text: "Save changes"; primary: true } SetButton { text: "Details"; ghost: true }
                SetButton { text: "Small"; small: true } SetButton { text: "Scan again"; icon: "refresh" }
                SetButton { text: "Run"; busy: true } SetButton { id: doneBtn; text: "Copy"; doneText: "Copied" } }
            H { text: "DESTRUCTIVE  ·  at rest · ARMED (asks for the second click) · at rest   |   main" }
            Row { spacing: Theme.s4
                SetButton { text: "Forget network"; danger: true; confirmText: "Forget HomeNet" }
                SetButton { id: armedBtn; text: "Delete snapshot"; danger: true; confirmText: "Delete 4 snapshots" }
                SetButton { id: hovBtn; text: "Restart shell"; danger: true }
                SetButton { id: focBtn; text: "Apply"; primary: true } }
            H { text: "INDEX  ·  rest · current · rest   (hover, focus and press: KitTest proves them by pixels)" }
            Column { width: 240; spacing: Theme.s2
                SetIndexRow { width: 240; disc: "go-home"; glyph: "home"; label: "Home" }
                SetIndexRow { width: 240; disc: "preferences-system"; glyph: "display"; label: "System"; count: "11"; current: true }
                SetIndexRow { id: idxHov; width: 240; disc: "nyxus-netusage"; glyph: "net"; label: "Network & internet"; count: "2" } }
        }
    }
    Timer {
        interval: 2500; running: true
        onTriggered: {
            armedBtn.press();                                         // first click arms
            valOpen.forceActiveFocus(); tc.keyClick(Qt.Key_Space);    // the value pill's list, open
            tc.wait(300);
            var p = hovRow.mapToItem(kit, hovRow.width * 0.4, hovRow.height / 2);
            tc.mouseMove(kit, p.x, p.y);                               // one hovered row for the picture
            console.log("PV: gallery states set; armed=" + armedBtn._armed + " pill focused=" + valOpen.activeFocus + " row lit=" + hovRow.hot);
        }
    }
}
