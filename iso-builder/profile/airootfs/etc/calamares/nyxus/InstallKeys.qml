/* The installer's two notice pages about the keyboard (T-0137, W4-03).
 *
 * WHAT THEY SAY. The disk passphrase and the password are typed blind, and each is asked for again by a program with a
 * keyboard of its own. So before each one, a page says which keyboard types it.
 *
 * WHAT THEY DO. Calamares tells nobody which page it is on, except its own QML. The disk page's copy of this file writes
 * the page and the picked layout to /run/nyxus-install-keymap/page.ini at every change, also while other pages are
 * shown. `nyxus-install-keymap follow` sets the live desktop's keyboard for that page and answers in now.ini with the
 * keyboard the desktop really has. What is shown here comes from that answer, never from what was picked.
 */
import QtCore
import QtQuick
import io.calamares.core 1.0
import io.calamares.ui 1.0

Rectangle {
    id: root
    property string kind: "disk"
    // The pages in the order of settings.conf (tests/test_t0137_keyboard.py compares them).
    readonly property var pages: ["welcome", "locale", "disk-keys", "partition", "keyboard", "password-keys", "users",
                                  "summary", "install", "finished"]
    property string folder: "file:///run/nyxus-install-keymap/"
    // set in the handler below, not a binding: the binding and the handler hang on the same signal, in no fixed order
    property string page: ""
    property int turns: 0                               // the disk page's copy counts, so that an answer to an earlier page is known
    function turn() {
        root.turns += 1;
        root.answered = false;
        root.page = root.pages[ViewManager.currentStepIndex] || "";
        root.send();
        Qt.callLater(root.look);                        // when both copies have had the signal, and the count is in the file
    }

    color: "#050407"                                    // the ground in stylesheet.qss, the colour of every other page

    // ── the page, for the helper ───────────────────────────────────────────
    readonly property string session: Date.now().toString(36) + Math.random().toString(36).slice(2)
    Settings { id: out; location: root.folder + "page.ini" }
    function send() {
        if (root.kind !== "disk")
            return;
        out.setValue("page", root.page);
        // Global has them once the keyboard page has been left; it is empty before that
        out.setValue("layout", String(Global.value("keyboardLayout") || ""));
        out.setValue("variant", String(Global.value("keyboardVariant") || ""));
        out.setValue("turn", String(root.turns));
        out.setValue("session", root.session);
        out.sync();
    }
    Connections {
        target: ViewManager
        function onCurrentStepChanged() { root.turn(); }
    }
    Component.onCompleted: root.turn()

    // ── the helper's answer ────────────────────────────────────────────────
    Settings { id: back; location: root.folder + "now.ini" }
    property bool answered: false                       // the helper has seen the page that is shown now
    property string keymap: ""                          // "de/nodeadkeys/"
    property string layoutName: ""
    property string switchKeys: ""
    property bool pair: false
    property string refused: ""
    property int unanswered: 0
    function look() {
        back.sync();
        out.sync();
        root.answered = root.page !== "" && ["page", "session", "turn"].every(k => String(out.value(k, "?")) === String(back.value(k, "")))
                        && String(back.value("page", "")) === root.page;
        if (root.answered) {
            root.unanswered = 0;
            root.keymap = String(back.value("keymap", ""));
            root.layoutName = String(back.value("name", ""));
            root.switchKeys = String(back.value("keys", ""));
            root.pair = String(back.value("pair", "")) === "1";
            root.refused = String(back.value("refused", ""));
        } else {
            root.unanswered += 1;
            // the helper was started again and lost the page, or its first page.ini is not there yet
            root.send();
        }
        root.follow();
    }
    Timer { interval: 250; repeat: true; running: true; onTriggered: root.look() }

    // ── a password that was typed before the keyboard was changed ──────────
    property string typedWith: ""
    property bool mixed: false
    function follow() {
        if (!root.answered)
            return;
        if (root.page === "users") {
            root.typedWith = root.keymap;
        } else if (root.page === "password-keys" && root.typedWith !== "" && root.typedWith !== root.keymap) {
            root.mixed = true;                          // stays: nobody can say from here whether it was typed again
        }
    }

    // ── words ──────────────────────────────────────────────────────────────
    // Calamares translates its own pages; these are ours, so they carry their words with them. The language is the one
    // picked on the first page.
    property string language: Qt.locale().name.slice(0, 2)
    function onActivate() { root.language = Qt.locale().name.slice(0, 2); root.look(); }
    function onLeave() {}
    readonly property string us: "English (US)"
    readonly property var words: ({
        en: {
            disk: "The disk passphrase is typed on a US keyboard",
            disk1: "If you encrypt a disk on the next page, the computer asks for its passphrase at every start, before Nyxus Suxyn is running. At that moment it only knows the US keyboard, whatever is printed on your keys.",
            disk2: "So the next page types with a US keyboard too. A letter may sit under a different key than you are used to. Press the same keys at the start, and the disk opens.",
            disk3: "You pick your own keyboard on the page after that. It is used for everything else.",
            pass: "Your password is typed with this keyboard",
            pass1: "The login screen and the lock screen use the same keyboard, so what you type on the next page works there.",
            wait: "Reading the keyboard…",
            none: "Your keyboard could not be set here, so the next page and the login screen use %1.",
            pair: "%2 cannot type the letters a to z, so %1 is beside it. The login screen starts with %1. Press %3 to switch.",
            refused: "%2 cannot be used for signing in, so the next page and the login screen use %1. To use another one, go back.",
            mixed: "You have changed the keyboard since you typed your password. Empty all password boxes on the next page and type it again, or you will not be able to sign in."
        },
        es: {
            disk: "La frase de contraseña del disco se escribe con un teclado de EE. UU.",
            disk1: "Si cifras un disco en la página siguiente, el equipo pide su frase de contraseña en cada inicio, antes de que Nyxus Suxyn esté en marcha. En ese momento solo conoce el teclado de EE. UU., sin importar lo que esté impreso en tus teclas.",
            disk2: "Por eso la página siguiente también escribe con un teclado de EE. UU. Puede que una letra esté en otra tecla. Pulsa las mismas teclas al iniciar y el disco se abre.",
            disk3: "Tu propio teclado lo eliges en la página que viene después. Se usa para todo lo demás.",
            pass: "Tu contraseña se escribe con este teclado",
            pass1: "La pantalla de inicio de sesión y la de bloqueo usan el mismo teclado, así que lo que escribas en la página siguiente funciona allí.",
            wait: "Leyendo el teclado…",
            none: "No se pudo configurar tu teclado aquí, así que la página siguiente y la pantalla de inicio de sesión usan %1.",
            pair: "%2 no puede escribir las letras de la a a la z, así que %1 está a su lado. La pantalla de inicio de sesión empieza con %1. Pulsa %3 para cambiar.",
            refused: "%2 no se puede usar para iniciar sesión, así que la página siguiente y la pantalla de inicio de sesión usan %1. Para usar otro, vuelve atrás.",
            mixed: "Has cambiado el teclado después de escribir tu contraseña. Vacía todas las casillas de contraseña de la página siguiente y escríbela otra vez, o no podrás iniciar sesión."
        },
        fr: {
            disk: "La phrase secrète du disque se tape avec un clavier américain",
            disk1: "Si vous chiffrez un disque à la page suivante, l'ordinateur demande sa phrase secrète à chaque démarrage, avant que Nyxus Suxyn ne fonctionne. À ce moment, il ne connaît que le clavier américain, quoi qu'il soit imprimé sur vos touches.",
            disk2: "La page suivante utilise donc aussi un clavier américain. Une lettre peut se trouver sur une autre touche que d'habitude. Appuyez sur les mêmes touches au démarrage, et le disque s'ouvre.",
            disk3: "Vous choisissez votre propre clavier à la page d'après. Il sert pour tout le reste.",
            pass: "Votre mot de passe se tape avec ce clavier",
            pass1: "L'écran de connexion et l'écran de verrouillage utilisent le même clavier : ce que vous tapez à la page suivante y fonctionne.",
            wait: "Lecture du clavier…",
            none: "Votre clavier n'a pas pu être réglé ici : la page suivante et l'écran de connexion utilisent %1.",
            pair: "%2 ne permet pas de taper les lettres de a à z ; %1 est donc à côté. L'écran de connexion commence avec %1. Appuyez sur %3 pour changer.",
            refused: "%2 ne peut pas servir à la connexion : la page suivante et l'écran de connexion utilisent %1. Pour en choisir un autre, revenez en arrière.",
            mixed: "Vous avez changé de clavier après avoir tapé votre mot de passe. Videz toutes les cases de mot de passe à la page suivante et tapez-le de nouveau, sinon vous ne pourrez pas vous connecter."
        }
    })
    function say(key) {
        return (root.words[root.language] || root.words.en)[key].replace(/%1/g, root.us)
            .replace(/%2/g, root.refused !== "" ? root.refused : root.layoutName).replace(/%3/g, root.switchKeys);
    }
    readonly property bool disk: root.kind === "disk"
    readonly property bool lost: !root.answered && root.unanswered > 12         // three seconds
    readonly property string bigName: root.disk || root.lost ? root.us : !root.answered ? root.say("wait")
                                      : root.pair ? root.us + " + " + root.layoutName : root.layoutName
    readonly property string note: {
        if (root.disk) return "";
        if (root.lost) return root.say("none");
        if (!root.answered) return "";
        return root.refused !== "" ? root.say("refused") : root.pair ? root.say("pair") : "";
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 28
        contentHeight: col.height
        clip: true
        Column {
            id: col
            width: flick.width
            spacing: 18
            component Words: Text {
                width: col.width
                visible: text !== ""
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                color: "#f4f1f6"
                font.family: "Inter"
                font.pixelSize: 16
                lineHeight: 1.25
            }
            Words { objectName: "title"; text: root.say(root.disk ? "disk" : "pass"); font.pixelSize: 24; font.weight: Font.DemiBold }
            Rectangle {
                width: Math.min(col.width, name.implicitWidth + 40)
                height: name.height + 24
                radius: 8
                color: "#0b090d"
                border.width: 1
                border.color: "#38f4f1f6"
                Words { id: name; objectName: "name"; x: 20; y: 12; width: Math.min(implicitWidth, col.width - 40); text: root.bigName; font.pixelSize: 19; lineHeight: 1 }
            }
            // The one thing here that ends in a locked door when it is not read.
            Words { objectName: "mixed"; text: !root.disk && root.mixed ? root.say("mixed") : ""; color: "#ff5c7a"; font.weight: Font.DemiBold }
            Words { objectName: "note"; text: root.note }
            Words { text: root.say(root.disk ? "disk1" : "pass1"); visible: root.disk || root.note === "" || root.pair }
            Words { text: root.disk ? root.say("disk2") : "" }
            Words { text: root.disk ? root.say("disk3") : "" }
        }
    }
}
