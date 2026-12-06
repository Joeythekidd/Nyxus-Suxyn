// R3Buttons - HARNESS ONLY (lead/foundation-r3). The 13 Settings buttons that had no icon (verifier r2, R1.j), each
// as its page now declares it (text, icon, danger), beside a neighbour from the same page that already had one.
// On the approved glass; render ice AND magma.
import QtQuick
import Quickshell
PreviewKit {
    id: kit
    name: "R3Buttons - the 13 buttons that drew no icon, as their pages declare them now"
    StandInWindow {}
    component H: Text { renderType: Theme.textCrisp; color: Theme.textMuted; font.family: Theme.fNum; font.pixelSize: Theme.tLabel; font.letterSpacing: Theme.trackLabel }
    StartSlab { x: 16; y: 8; width: 1000; height: 560; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.surface }
    Column {
        x: 32; y: 20; spacing: Theme.s4
        H { text: "DRIVES  ·  Format (had one) · Eject" }
        Row { spacing: Theme.s4; SetButton { text: "Format…"; icon: "trash" } SetButton { text: "Eject"; icon: "eject"; danger: true } }
        H { text: "LANGUAGE  ·  Up (had one) · Down · Remove" }
        Row { spacing: Theme.s4; SetButton { text: "Up"; icon: "up" } SetButton { text: "Down"; icon: "down" } SetButton { text: "Remove"; icon: "x" } }
        H { text: "NETWORK  ·  Wi-Fi password Show · Hide (the same button, both labels)" }
        Row { spacing: Theme.s4; SetButton { text: "Show"; icon: "eye" } SetButton { text: "Hide"; icon: "eye-off" } }
        H { text: "SERVICES  ·  Start · Stop · Restart · Enable (had one)" }
        Row { spacing: Theme.s4; SetButton { text: "Start"; icon: "play" } SetButton { text: "Stop"; icon: "stop"; danger: true }
            SetButton { text: "Restart"; icon: "refresh" } SetButton { text: "Enable"; icon: "check" } }
        H { text: "SHORTCUTS  ·  Edit   |   SOUND  ·  Play a test tone · Preview all" }
        Row { spacing: Theme.s4; SetButton { text: "Edit"; icon: "pen" } SetButton { text: "Play a test tone"; icon: "play" } SetButton { text: "Preview all"; icon: "play" } }
        H { text: "ACCOUNT  ·  Remove (a user) · Add user…" }
        Row { spacing: Theme.s4; SetButton { text: "Remove"; icon: "user-minus"; danger: true } SetButton { text: "Add user…"; icon: "user-plus" } }
    }
}
