// MenuTest - HARNESS ONLY. Lane 4: every row acts, submenu by pointer and keyboard, danger arms.
import QtQuick
import QtTest
PreviewKit {
    id: kit
    name: "menu"
    sceneW: 700; sceneH: 520
    property string got: ""
    MenuCard { id: card; x: 220; y: 60; hostX: 220; hostY: 60; boundsW: 700; boundsFloor: 520
        title: "Test"
        entries: [
            { label: "Open", action: function () { kit.got = "open" } },
            { label: "Open with…", items: [ { label: "Firefox", action: function () { kit.got = "ff" } }, { label: "Editor", action: function () { kit.got = "ed" } } ] },
            { separator: true },
            { label: "Delete permanently", danger: true, action: function () { kit.got = "del" } },
            { label: "Move to Trash", danger: true, action: function () { kit.got = "trash" } },
            { label: "Empty Trash…", danger: true, action: function () { kit.got = "empty" } }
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
            card.activateRow(3, true); kit.say(kit.got === "del" && card.armedIndex === -1, "second press acts -> " + kit.got);
            kit.got = ""; card.activateRow(3, true); card.currentIndex = 0; kit.say(card.armedIndex === -1, "moving away disarms");
            card.activateRow(4, true); kit.say(kit.got === "trash", "Move to Trash (recoverable) acts at once -> " + kit.got);
            card.activateRow(5, true); kit.say(kit.got === "empty", "an ellipsis row (own dialog) acts at once -> " + kit.got);
        } catch (e) { console.log("PV-TEST FAIL exception " + e + " @" + e.lineNumber); }
        console.log("PV-TEST END"); } }
}
