// MenuTest - HARNESS ONLY. Lane 4: every row acts, submenu by pointer and keyboard, danger arms.
// popups-safety: a confirming press must come after the double-click interval (MenuModel.confirmStep),
// so the second presses below wait kit.gap first; confirm:false rows carry their `why`.
import QtQuick
import QtTest
PreviewKit {
    id: kit
    name: "menu"
    sceneW: 700; sceneH: 520
    property string got: ""
    readonly property int gap: Math.max(400, Qt.styleHints.mouseDoubleClickInterval) + 120
    MenuCard { id: card; x: 220; y: 60; hostX: 220; hostY: 60; boundsW: 700; boundsFloor: 520
        title: "Test"
        entries: [
            { label: "Open", action: function () { kit.got = "open" } },
            { label: "Open with…", items: [ { label: "Firefox", action: function () { kit.got = "ff" } }, { label: "Editor", action: function () { kit.got = "ed" } } ] },
            { separator: true },
            { label: "Delete permanently", danger: true, confirm: true, action: function () { kit.got = "del" } },
            { label: "Move to Trash", danger: true, confirm: false, why: "recoverable", action: function () { kit.got = "trash" } },
            { label: "Empty Trash…", danger: true, confirm: false, why: "asks-itself", action: function () { kit.got = "empty" } },
            { label: "Uninstall", danger: true, confirm: true, action: function () { kit.got = "uninst" } },
            { label: "Format", danger: true, action: function () { kit.got = "format" } },
            { label: "Supprimer", danger: true, action: function () { kit.got = "supp" } },
            { label: "Sign out", confirm: true, action: function () { kit.got = "signout" } },
            { label: "Close", action: function () { kit.got = "close" } }
        ]
        onPicked: function (e) { if (e.action) e.action(); }
    }
    TestCase { id: tc; name: "menu"; when: false }
    function say(ok, what) { console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    function rowAt(i) { return card.rowItem ? card.rowItem(i) : null; }
    Timer { interval: 2500; running: true
        onTriggered: { try {
            card.currentIndex = -1; card.activateRow(0, true); kit.say(kit.got === "open", "activate Open -> " + kit.got);
            card.activateRow(1, true); kit.say(card.subIndex === 1 && card.sub !== null, "submenu row opens its card");
            card.closeSubmenu(); kit.got = "";
            card.currentIndex = 1; card.handleKey(Qt.Key_Right, "", 0); tc.wait(200);
            kit.say(card.subFocus === true, "Right opens and enters the submenu");
            card.handleKey(Qt.Key_Down, "", 0); card.handleKey(Qt.Key_Return, "", 0); tc.wait(100);
            kit.say(kit.got === "ed" || kit.got === "ff", "Enter in submenu acts -> " + kit.got);
            card.closeSubmenu(); card.currentIndex = 1; card.handleKey(Qt.Key_Right, "", 0); tc.wait(200);
            card.handleKey(Qt.Key_Left, "", 0); tc.wait(100);
            kit.say(card.subFocus === false, "Left leaves the submenu");
            kit.got = ""; card.activateRow(3, true); kit.say(kit.got === "" && card.armedIndex === 3, "Delete permanently: first press only arms");
            tc.wait(kit.gap); card.activateRow(3, true); kit.say(kit.got === "del" && card.armedIndex === -1, "second press acts -> " + kit.got);
            kit.got = ""; card.activateRow(3, true); card.currentIndex = 0; kit.say(card.armedIndex === -1, "moving away disarms");
            card.activateRow(4, true); kit.say(kit.got === "trash", "confirm:false row acts at once -> " + kit.got);
            card.activateRow(5, true); kit.say(kit.got === "empty", "an ellipsis row (own dialog) acts at once -> " + kit.got);
            // rows added for the rebuild: the guard is the FLAG, not the words
            var names = ["Uninstall","Format","Supprimer","Sign out"], idx = [6,7,8,9], keys = ["uninst","format","supp","signout"];
            for (var q = 0; q < 4; q++) {
                kit.got = ""; card.currentIndex = -1; card.activateRow(idx[q], true);
                kit.say(kit.got === "" && card.armedIndex === idx[q], names[q] + ": first press only arms");
                tc.wait(kit.gap); card.activateRow(idx[q], true); kit.say(kit.got === keys[q], names[q] + ": second press acts -> " + kit.got);
            }
            kit.got = ""; card.activateRow(10, true); kit.say(kit.got === "close", "unflagged non-danger row acts at once -> " + kit.got);
        } catch (e) { console.log("PV-TEST FAIL exception " + e + " @" + e.lineNumber); }
        console.log("PV-TEST END"); } }
}
