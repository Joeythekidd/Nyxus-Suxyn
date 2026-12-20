#!/usr/bin/env bash
# Hermetic regression test suite for T-0025 / P2-OOBE1a:
#   1. bin/nyxus-mail + applications/nyxus-mail.desktop (native QML Mail IPC wrapper)
#   2. bin/nyxus-editor + applications/nyxus-editor.desktop (native QML Text Editor IPC wrapper)
#   3. quickshell/Welcome.qml (in-overlay Turn Wi-Fi on button + Return/Enter text-input guard)
#   4. quickshell/Launcher.qml & quickshell/FlyCard.qml (account_display_name greeting & fallback)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test-p2-oobe1.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()   { echo "PASS  $*"; PASS=$((PASS + 1)); }
fail() { echo "FAIL  $*"; FAIL=$((FAIL + 1)); }

# ── Mock environment for hermetic wrapper tests ─────────────────────────────
MOCK_BIN="${TMP}/mock-bin"
NOQS_BIN="${TMP}/noqs-bin"
WORKDIR="${TMP}/work"
QS_LOG="${TMP}/qs.log"
mkdir -p "${MOCK_BIN}" "${NOQS_BIN}" "${WORKDIR}/sub"

# Provide core utilities in NOQS_BIN (everything except qs) so missing-qs test is hermetic
for util in bash realpath dirname basename cat printf sed grep; do
    p="$(command -v "${util}" || true)"
    if [[ -n "${p}" ]]; then
        ln -sf "${p}" "${NOQS_BIN}/${util}"
    fi
done

cat > "${MOCK_BIN}/qs" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
{
    printf '%s' "$#"
    for arg in "$@"; do
        printf '\t%s' "${arg}"
    done
    printf '\n'
} >> "${MOCK_QS_LOG}"

if [[ "${1:-}" != "ipc" || "${2:-}" != "call" ]]; then
    echo "Unexpected qs subcommand: $*" >&2
    exit 109
fi
shift 2

# Emulate real /usr/bin/qs CLI11 parsing: any -* option before `--` is parsed
# by CLI11 (-h/--help prints help and exits 0; unknown -* flags exit 109).
pos=()
parsing_opts=1
for arg in "$@"; do
    if [[ "${parsing_opts}" -eq 1 ]]; then
        if [[ "${arg}" == "--" ]]; then
            parsing_opts=0
            continue
        elif [[ "${arg}" == "-h" || "${arg}" == "--help" ]]; then
            echo "Call an IpcHandler function."
            echo "qs ipc call [OPTIONS] [target] [function] [arguments...]"
            exit 0
        elif [[ "${arg}" == -* ]]; then
            echo "The following argument was not expected: ${arg}" >&2
            exit 109
        fi
    fi
    pos+=("${arg}")
done

if [[ "${MOCK_QS_MODE:-ok}" == "notarget" ]]; then
    echo "Target not found."
    exit 0
elif [[ "${MOCK_QS_MODE:-ok}" == "fail" ]]; then
    echo "No running instances" >&2
    exit 1
fi
target="${pos[0]:-}"
method="${pos[1]:-}"
case "${target}:${method}" in
    mail:engage)   echo "mail" ;;
    mail:compose)  echo "compose" ;;
    mail:openeml)  echo "opening" ;;
    editor:engage) echo "editor" ;;
    editor:newdoc) echo "new" ;;
    editor:at)     echo "${pos[2]:-}" ;;
    *)             echo "ok" ;;
esac
EOF
chmod 0755 "${MOCK_BIN}/qs"

# ── 1. bin/nyxus-mail & applications/nyxus-mail.desktop ─────────────────────

if bash -n "${ROOT}/bin/nyxus-mail"; then
    ok "bin/nyxus-mail passes bash -n"
else
    fail "bin/nyxus-mail failed bash -n"
fi

if [[ -x "${ROOT}/bin/nyxus-mail" ]]; then
    ok "bin/nyxus-mail is executable"
else
    fail "bin/nyxus-mail is not executable"
fi

if ! grep -q '2>/dev/null' "${ROOT}/bin/nyxus-mail"; then
    ok "bin/nyxus-mail has zero 2>/dev/null stderr suppression"
else
    fail "bin/nyxus-mail contains forbidden 2>/dev/null"
fi

run_mail() {
    : > "${QS_LOG}"
    (
        cd "${WORKDIR}"
        MOCK_QS_LOG="${QS_LOG}" \
        MOCK_QS_MODE="${MOCK_QS_MODE:-ok}" \
        PATH="${MOCK_BIN}:${PATH}" \
        "${ROOT}/bin/nyxus-mail" "$@"
    )
}

# 1a. No args -> engage
out_1a="$(run_mail)"
if [[ "${out_1a}" == "mail" ]] && grep -qx $'5\tipc\tcall\t--\tmail\tengage' "${QS_LOG}"; then
    ok "nyxus-mail with no args calls mail engage with --"
else
    fail "nyxus-mail no-args out='${out_1a}' log='$(cat "${QS_LOG}")'"
fi

# 1b. mailto: URI (lowercase with query params & spaces encoded) -> compose intact
mailto_uri="mailto:alice@example.com?cc=bob@example.com&subject=Hello%20World&body=Line1%0ALine2"
out_1b="$(run_mail "${mailto_uri}")"
if [[ "${out_1b}" == "compose" ]] && grep -qx $'6\tipc\tcall\t--\tmail\tcompose\t'"${mailto_uri}" "${QS_LOG}"; then
    ok "nyxus-mail passes mailto: URI intact to mail compose"
else
    fail "nyxus-mail mailto out='${out_1b}' log='$(cat "${QS_LOG}")'"
fi

# 1c. Uppercase MAILTO: URI -> compose intact
out_1c="$(run_mail "MAILTO:team@example.org")"
if [[ "${out_1c}" == "compose" ]] && grep -qx $'6\tipc\tcall\t--\tmail\tcompose\tMAILTO:team@example.org' "${QS_LOG}"; then
    ok "nyxus-mail handles uppercase MAILTO: URI"
else
    fail "nyxus-mail MAILTO out='${out_1c}' log='$(cat "${QS_LOG}")'"
fi

# 1d. Bare email address -> compose
out_1d="$(run_mail "user@example.net")"
if [[ "${out_1d}" == "compose" ]] && grep -qx $'6\tipc\tcall\t--\tmail\tcompose\tuser@example.net' "${QS_LOG}"; then
    ok "nyxus-mail handles bare email address via mail compose"
else
    fail "nyxus-mail bare address out='${out_1d}' log='$(cat "${QS_LOG}")'"
fi

# 1e. --compose flag
out_1e="$(run_mail --compose)"
if [[ "${out_1e}" == "compose" ]] && grep -qx $'6\tipc\tcall\t--\tmail\tcompose\t' "${QS_LOG}"; then
    ok "nyxus-mail --compose opens empty composer"
else
    fail "nyxus-mail --compose out='${out_1e}' log='$(cat "${QS_LOG}")'"
fi

# 1e2. CLI11 leading-dash regression tests: -- "-alice@example.com" & --compose "-h"
out_1e2="$(run_mail -- "-alice@example.com")"
if [[ "${out_1e2}" == "compose" ]] && grep -qx $'6\tipc\tcall\t--\tmail\tcompose\t-alice@example.com' "${QS_LOG}"; then
    ok "nyxus-mail -- -alice@example.com passes leading-dash address past qs CLI11"
else
    fail "nyxus-mail leading-dash address out='${out_1e2}' log='$(cat "${QS_LOG}")'"
fi

out_1e3="$(run_mail --compose "-h")"
if [[ "${out_1e3}" == "compose" ]] && grep -qx $'6\tipc\tcall\t--\tmail\tcompose\t-h' "${QS_LOG}"; then
    ok "nyxus-mail --compose -h passes -h past qs CLI11 instead of triggering qs help"
else
    fail "nyxus-mail --compose -h out='${out_1e3}' log='$(cat "${QS_LOG}")'"
fi

rc_1e4=0
err_1e4="$(run_mail --bogus 2>&1)" || rc_1e4=$?
if [[ "${rc_1e4}" -eq 2 && "${err_1e4}" == *"unknown option"* ]]; then
    ok "nyxus-mail rejects unknown flag --bogus with exit 2"
else
    fail "nyxus-mail --bogus rc=${rc_1e4} err='${err_1e4}'"
fi

# 1f. Existing relative .eml file with spaces -> openeml with resolved abs path
printf 'From: a@example.com\nSubject: Hi\n\nBody\n' > "${WORKDIR}/My Saved Mail.eml"
out_1f="$(run_mail "My Saved Mail.eml")"
if [[ "${out_1f}" == "opening" ]] && grep -qx $'6\tipc\tcall\t--\tmail\topeneml\t'"${WORKDIR}/My Saved Mail.eml" "${QS_LOG}"; then
    ok "nyxus-mail resolves relative .eml with spaces and calls openeml"
else
    fail "nyxus-mail .eml out='${out_1f}' log='$(cat "${QS_LOG}")'"
fi

# 1g. file:// URI to .eml with %20 and %25
printf 'From: b@example.com\n\nHi\n' > "${WORKDIR}/Mail %1.eml"
out_1g="$(run_mail "file://${WORKDIR}/Mail%20%251.eml")"
if [[ "${out_1g}" == "opening" ]] && grep -qx $'6\tipc\tcall\t--\tmail\topeneml\t'"${WORKDIR}/Mail %1.eml" "${QS_LOG}"; then
    ok "nyxus-mail decodes file:// URI for .eml files"
else
    fail "nyxus-mail file:// out='${out_1g}' log='$(cat "${QS_LOG}")'"
fi

# 1h. -- separator with leading-dash .eml filename
printf 'From: c@example.com\n\nHi\n' > "${WORKDIR}/-draft.eml"
out_1h="$(run_mail -- "-draft.eml")"
if [[ "${out_1h}" == "opening" ]] && grep -qx $'6\tipc\tcall\t--\tmail\topeneml\t'"${WORKDIR}/-draft.eml" "${QS_LOG}"; then
    ok "nyxus-mail handles -- separator with leading-dash .eml file"
else
    fail "nyxus-mail leading-dash out='${out_1h}' log='$(cat "${QS_LOG}")'"
fi

# 1i. Nonexistent .eml file exits 1 cleanly
rc_1i=0
err_1i="$(run_mail "${WORKDIR}/does-not-exist.eml" 2>&1)" || rc_1i=$?
if [[ "${rc_1i}" -eq 1 && "${err_1i}" == *"no such file"* ]]; then
    ok "nyxus-mail exits 1 on nonexistent file"
else
    fail "nyxus-mail nonexistent rc=${rc_1i} err='${err_1i}'"
fi

# 1j. --version & --help
out_1j_ver="$(run_mail --version)"
out_1j_help="$(run_mail --help)"
if [[ "${out_1j_ver}" == *"nyxus-mail"* && "${out_1j_help}" == *"Usage: nyxus-mail"* ]]; then
    ok "nyxus-mail supports --version and --help"
else
    fail "nyxus-mail --version/--help ver='${out_1j_ver}' help='${out_1j_help}'"
fi

# 1k. Target not found -> exit 2, qs fail -> exit 1, missing qs -> exit 2
rc_1k1=0
err_1k1="$(MOCK_QS_MODE=notarget run_mail 2>&1)" || rc_1k1=$?
rc_1k2=0
err_1k2="$(MOCK_QS_MODE=fail run_mail 2>&1)" || rc_1k2=$?
rc_1k3=0
err_1k3="$(PATH="${NOQS_BIN}" "${ROOT}/bin/nyxus-mail" 2>&1)" || rc_1k3=$?
if [[ "${rc_1k1}" -eq 2 && "${err_1k1}" == *"no 'mail' target"* && "${rc_1k2}" -eq 1 && "${rc_1k3}" -eq 2 ]]; then
    ok "nyxus-mail reports missing target (exit 2), qs failure (exit 1), and missing qs (exit 2)"
else
    fail "nyxus-mail error codes rc1=${rc_1k1} rc2=${rc_1k2} rc3=${rc_1k3} e1='${err_1k1}' e2='${err_1k2}' e3='${err_1k3}'"
fi

# ── 2. bin/nyxus-editor & applications/nyxus-editor.desktop ─────────────────

if bash -n "${ROOT}/bin/nyxus-editor"; then
    ok "bin/nyxus-editor passes bash -n"
else
    fail "bin/nyxus-editor failed bash -n"
fi

if [[ -x "${ROOT}/bin/nyxus-editor" ]]; then
    ok "bin/nyxus-editor is executable"
else
    fail "bin/nyxus-editor is not executable"
fi

if ! grep -q '2>/dev/null' "${ROOT}/bin/nyxus-editor"; then
    ok "bin/nyxus-editor has zero 2>/dev/null stderr suppression"
else
    fail "bin/nyxus-editor contains forbidden 2>/dev/null"
fi

run_editor() {
    : > "${QS_LOG}"
    (
        cd "${WORKDIR}"
        MOCK_QS_LOG="${QS_LOG}" \
        MOCK_QS_MODE="${MOCK_QS_MODE:-ok}" \
        PATH="${MOCK_BIN}:${PATH}" \
        "${ROOT}/bin/nyxus-editor" "$@"
    )
}

# 2a. No args -> engage
out_2a="$(run_editor)"
if [[ "${out_2a}" == "editor" ]] && grep -qx $'5\tipc\tcall\t--\teditor\tengage' "${QS_LOG}"; then
    ok "nyxus-editor with no args calls editor engage with --"
else
    fail "nyxus-editor no-args out='${out_2a}' log='$(cat "${QS_LOG}")'"
fi

# 2b. --new -> newdoc
out_2b="$(run_editor --new)"
if [[ "${out_2b}" == "new" ]] && grep -qx $'5\tipc\tcall\t--\teditor\tnewdoc' "${QS_LOG}"; then
    ok "nyxus-editor --new calls editor newdoc"
else
    fail "nyxus-editor --new out='${out_2b}' log='$(cat "${QS_LOG}")'"
fi

# 2c. Single relative file with spaces -> resolved absolute path
out_2c="$(run_editor "My Notes (Draft).txt")"
expected_2c="${WORKDIR}/My Notes (Draft).txt"
if [[ "${out_2c}" == "${expected_2c}" ]] && grep -qx $'6\tipc\tcall\t--\teditor\tat\t'"${expected_2c}" "${QS_LOG}"; then
    ok "nyxus-editor resolves single relative file with spaces"
else
    fail "nyxus-editor single file out='${out_2c}' log='$(cat "${QS_LOG}")'"
fi

# 2d. Multiple files + file:// URI with %20 and %25 -> calls editor at for each
out_2d="$(run_editor "File One.txt" "./sub/File Two.md" "file:///tmp/My%20Code/Script%20%251.py")"
l1_2d="$(sed -n '1p' "${QS_LOG}")"
l2_2d="$(sed -n '2p' "${QS_LOG}")"
l3_2d="$(sed -n '3p' "${QS_LOG}")"
if [[ "${out_2d}" == *"/tmp/My Code/Script %1.py"* \
   && "${l1_2d}" == $'6\tipc\tcall\t--\teditor\tat\t'"${WORKDIR}/File One.txt" \
   && "${l2_2d}" == $'6\tipc\tcall\t--\teditor\tat\t'"${WORKDIR}/sub/File Two.md" \
   && "${l3_2d}" == $'6\tipc\tcall\t--\teditor\tat\t/tmp/My Code/Script %1.py' ]]; then
    ok "nyxus-editor opens multiple files and decoded file:// URIs in order"
else
    fail "nyxus-editor multi-file out='${out_2d}' l1='${l1_2d}' l2='${l2_2d}' l3='${l3_2d}'"
fi

# 2e. -- separator with leading-dash filename
out_2e="$(run_editor -- "-weird.txt")"
expected_2e="${WORKDIR}/-weird.txt"
if [[ "${out_2e}" == "${expected_2e}" ]] && grep -qx $'6\tipc\tcall\t--\teditor\tat\t'"${expected_2e}" "${QS_LOG}"; then
    ok "nyxus-editor handles -- separator for leading-dash filenames"
else
    fail "nyxus-editor leading-dash out='${out_2e}' log='$(cat "${QS_LOG}")'"
fi

# 2e2. Unknown flag rejection, --new + file rejection, and anchored Target not found check
rc_2e2=0
err_2e2="$(run_editor --bogus 2>&1)" || rc_2e2=$?
rc_2e3=0
err_2e3="$(run_editor --new "file.txt" 2>&1)" || rc_2e3=$?
out_2e4="$(run_editor "Target not found..txt")"
expected_2e4="${WORKDIR}/Target not found..txt"
if [[ "${rc_2e2}" -eq 2 && "${err_2e2}" == *"unknown option"* \
   && "${rc_2e3}" -eq 2 && "${err_2e3}" == *"--new"* \
   && "${out_2e4}" == "${expected_2e4}" ]]; then
    ok "nyxus-editor rejects unknown flags & --new+file (exit 2), and anchors Target not found check"
else
    fail "nyxus-editor edge checks rc2=${rc_2e2} e2='${err_2e2}' rc3=${rc_2e3} e3='${err_2e3}' out4='${out_2e4}'"
fi

# 2f. --version & --help
out_2f_ver="$(run_editor --version)"
out_2f_help="$(run_editor --help)"
if [[ "${out_2f_ver}" == *"nyxus-editor"* && "${out_2f_help}" == *"Usage: nyxus-editor"* ]]; then
    ok "nyxus-editor supports --version and --help"
else
    fail "nyxus-editor --version/--help ver='${out_2f_ver}' help='${out_2f_help}'"
fi

# 2g. Missing target / qs fail / missing qs
rc_2g1=0
err_2g1="$(MOCK_QS_MODE=notarget run_editor 2>&1)" || rc_2g1=$?
rc_2g2=0
err_2g2="$(MOCK_QS_MODE=fail run_editor 2>&1)" || rc_2g2=$?
rc_2g3=0
err_2g3="$(PATH="${NOQS_BIN}" "${ROOT}/bin/nyxus-editor" 2>&1)" || rc_2g3=$?
if [[ "${rc_2g1}" -eq 2 && "${err_2g1}" == *"no 'editor' target"* \
   && "${rc_2g2}" -eq 1 && "${err_2g2}" == *"No running instances"* \
   && "${rc_2g3}" -eq 2 && "${err_2g3}" == *"not running"* ]]; then
    ok "nyxus-editor reports missing target (exit 2), qs failure (exit 1), and missing qs (exit 2)"
else
    fail "nyxus-editor error codes rc1=${rc_2g1} rc2=${rc_2g2} rc3=${rc_2g3} e1='${err_2g1}' e2='${err_2g2}' e3='${err_2g3}'"
fi

# 2h. desktop-file-validate (required — must fail if missing) + desktop metadata checks
if command -v desktop-file-validate >/dev/null; then
    if desktop-file-validate "${ROOT}/applications/nyxus-mail.desktop" "${ROOT}/applications/nyxus-editor.desktop"; then
        ok "desktop-file-validate passes cleanly on nyxus-mail.desktop and nyxus-editor.desktop"
    else
        fail "desktop-file-validate failed"
    fi
else
    fail "desktop-file-validate is not installed (required gate)"
fi

if python3 - "${ROOT}" <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])

mail_d = (root / "applications" / "nyxus-mail.desktop").read_text(encoding="utf-8")
assert re.search(r"^Exec=nyxus-mail %u$", mail_d, re.M), "nyxus-mail.desktop Exec must be bare 'nyxus-mail %u' (for build-iso.sh staging check)"
assert re.search(r"^TryExec=nyxus-mail$", mail_d, re.M), "nyxus-mail.desktop missing TryExec=nyxus-mail"
assert re.search(r"^StartupWMClass=org\.quickshell$", mail_d, re.M), "nyxus-mail.desktop must set StartupWMClass=org.quickshell"
assert re.search(r"^MimeType=.*x-scheme-handler/mailto;", mail_d, re.M), "nyxus-mail.desktop must claim x-scheme-handler/mailto"
assert re.search(r"^MimeType=.*message/rfc822;", mail_d, re.M), "nyxus-mail.desktop must claim message/rfc822"
assert "/home/" not in mail_d, "nyxus-mail.desktop must not contain /home/"

ed_d = (root / "applications" / "nyxus-editor.desktop").read_text(encoding="utf-8")
assert re.search(r"^Exec=nyxus-editor %F$", ed_d, re.M), "nyxus-editor.desktop Exec must be bare 'nyxus-editor %F' (for build-iso.sh staging check)"
assert re.search(r"^TryExec=nyxus-editor$", ed_d, re.M), "nyxus-editor.desktop missing TryExec=nyxus-editor"
assert re.search(r"^StartupWMClass=org\.quickshell$", ed_d, re.M), "nyxus-editor.desktop must set StartupWMClass=org.quickshell"
assert re.search(r"^MimeType=.*text/plain;", ed_d, re.M), "nyxus-editor.desktop must claim text/plain"
assert re.search(r"^MimeType=.*text/markdown;", ed_d, re.M), "nyxus-editor.desktop must claim text/markdown"
assert "/home/" not in ed_d, "nyxus-editor.desktop must not contain /home/"

# Verify IPC targets and methods actually exist in AppDoors.qml
doors = (root / "quickshell" / "AppDoors.qml").read_text(encoding="utf-8")
for block_target, methods in (("mail", ("engage", "compose", "openeml")), ("editor", ("engage", "at", "newdoc"))):
    m = re.search(r'IpcHandler\s*\{\s*target:\s*"' + block_target + r'"([\s\S]*?)\n    \}', doors)
    assert m, f"AppDoors.qml missing target '{block_target}'"
    for fn in methods:
        assert re.search(r'\bfunction\s+' + fn + r'\s*\(', m.group(1)), f"AppDoors.qml target '{block_target}' missing {fn}()"
PY
then
    ok "desktop entries match build-iso.sh staging and AppDoors.qml IPC contracts"
else
    fail "desktop entries or AppDoors.qml contract check failed"
fi

# ── 3. quickshell/Welcome.qml behavioral & structural verification ──────────

if node - "${ROOT}/quickshell/Welcome.qml" <<'JS'
const fs = require("fs");
const assert = require("assert");

const src = fs.readFileSync(process.argv[2], "utf8");

// 3a. Must NOT use non-existent root.activeFocusItem; must read keys.Window.activeFocusItem
assert(!src.includes("root.activeFocusItem"), "Welcome.qml must not read missing root.activeFocusItem");
assert(/readonly property bool _editing:\s*root\.isTextInputItem\(keys\.Window\.activeFocusItem\)/.test(src),
    "Welcome.qml must bind _editing via root.isTextInputItem(keys.Window.activeFocusItem)");

// 3b. Extract and run isTextInputItem() against real Qt 6 QML toString() values
const isTiMatch = src.match(/function isTextInputItem\(it\)\s*\{([\s\S]*?)\n    \}/);
assert(isTiMatch, "Welcome.qml must define isTextInputItem(it)");
const isTextInputItem = new Function("it", isTiMatch[1]);

for (const sample of [
    "QQuickTextInput(0x55a12340)",
    "QQuickTextEdit(0x55a12350)",
    "QQuickTextField(0x55a12360)",
    "TextField_QMLTYPE_42(0x55a12370)",
    "QQuickTextArea(0x55a12380)",
    "TextInput(0x1)"
]) {
    assert.strictEqual(isTextInputItem(sample), true, `Expected text input match for ${sample}`);
}
for (const nonInput of [null, undefined, "", "QQuickFocusScope(0x1)", "SetButton_QMLTYPE_9(0x2)", "QQuickRectangle(0x3)"]) {
    assert.strictEqual(isTextInputItem(nonInput), false, `Expected non-input for ${nonInput}`);
}

// 3c. Verify Return and Enter handlers are guarded by !root._editing and test real logic
const retMatch = src.match(/Keys\.onReturnPressed:\s*function\s*\(e\)\s*\{([^\n]+)\}/);
const entMatch = src.match(/Keys\.onEnterPressed:\s*function\s*\(e\)\s*\{([^\n]+)\}/);
assert(retMatch && entMatch, "Welcome.qml must guard Keys.onReturnPressed and Keys.onEnterPressed with function(e)");

const runReturn = new Function("root", "e", retMatch[1]);
const runEnter = new Function("root", "e", entMatch[1]);

let advanced = 0;
const fakeRoot = { _editing: true, next() { advanced++; } };
const e1 = { accepted: true };
runReturn(fakeRoot, e1);
assert.strictEqual(advanced, 0, "Return while editing must NOT advance wizard step");
assert.strictEqual(e1.accepted, false, "Return while editing must leave event unaccepted");

const e2 = { accepted: true };
runEnter(fakeRoot, e2);
assert.strictEqual(advanced, 0, "Enter while editing must NOT advance wizard step");
assert.strictEqual(e2.accepted, false, "Enter while editing must leave event unaccepted");

fakeRoot._editing = false;
const e3 = { accepted: true };
runReturn(fakeRoot, e3);
assert.strictEqual(advanced, 1, "Return outside text input must advance wizard step");

const e4 = { accepted: true };
runEnter(fakeRoot, e4);
assert.strictEqual(advanced, 2, "Enter outside text input must advance wizard step");

// 3d. Verify Turn Wi-Fi on button, updated non-contradictory copy, busy state, retry/error handling
const cWifiMatch = src.match(/id:\s*cWifi([\s\S]*?)\n    Component\s*\{/);
assert(cWifiMatch, "Welcome.qml must define cWifi component");
const cWifi = cWifiMatch[1];
assert(!cWifi.includes("Turn it on from the quick settings (the flyout)"),
    "cWifi must not tell the user to open the unreachable flyout when Wi-Fi is off");
assert(/visible:\s*Sys\.hasWifi\s*&&\s*!Sys\.wifiOn/.test(cWifi), "cWifi must show Wi-Fi enable control when Sys.hasWifi && !Sys.wifiOn");
assert(/SetButton\s*\{[\s\S]*?id:\s*wifiEnableBtn[\s\S]*?icon:\s*"wifi"[\s\S]*?busy:\s*root\.wifiEnabling[\s\S]*?Turn Wi-Fi on[\s\S]*?onClicked:\s*root\.enableWifi\(\)/.test(cWifi),
    "cWifi must render wifiEnableBtn with busy: root.wifiEnabling, wifi icon, 'Turn Wi-Fi on', calling root.enableWifi()");
assert(/visible:\s*Sys\.hasWifi\s*&&\s*Sys\.wifiOn\s*&&\s*wp\.nets\.length === 0\s*&&\s*root\.wifiScanError === ""/.test(cWifi),
    "cWifi must hide 'Looking for networks...' when wifiScanError is surfaced");
assert(/textFormat:\s*Text\.PlainText[\s\S]*?root\.wifiEnableError[\s\S]*?root\.wifiScanError/.test(cWifi),
    "cWifi status text must render PlainText and surface both wifiEnableError and wifiScanError");

const enableMatch = src.match(/function enableWifi\(\)\s*\{([\s\S]*?)\n    \}/);
assert(enableMatch, "Welcome.qml must define enableWifi()");
const enableWifi = new Function("root", "Sys", "wifiEnableTimer", enableMatch[1]);

let toggles = 0, timerRestarts = 0;
const fakeTimer = { restart() { timerRestarts++; }, stop() {} };
const wifiRoot = { wifiEnabling: false, wifiEnableError: "old", wifiScanError: "oldScan" };
const sysState = { hasWifi: true, wifiOn: false, toggleWifi() { toggles++; } };
enableWifi(wifiRoot, sysState, fakeTimer);
assert.strictEqual(toggles, 1, "enableWifi must call Sys.toggleWifi() when Wi-Fi is off");
assert.strictEqual(wifiRoot.wifiEnabling, true, "enableWifi must mark wifiEnabling true");
assert.strictEqual(wifiRoot.wifiEnableError, "", "enableWifi must clear previous wifiEnableError");
assert.strictEqual(timerRestarts, 1, "enableWifi must start wifiEnableTimer");
enableWifi(wifiRoot, sysState, fakeTimer);
assert.strictEqual(toggles, 1, "enableWifi must ignore double-click while wifiEnabling is true");

sysState.wifiOn = true;
wifiRoot.wifiEnabling = false;
enableWifi(wifiRoot, sysState, fakeTimer);
assert.strictEqual(toggles, 1, "enableWifi must be idempotent when Wi-Fi is already on");

const noWifiSys = { hasWifi: false, wifiOn: false, toggleWifi() { toggles++; } };
enableWifi(wifiRoot, noWifiSys, fakeTimer);
assert.strictEqual(toggles, 1, "enableWifi must do nothing when computer has no Wi-Fi adapter");

// 3e. Verify rescan StdioCollector stderr, retry timer (max 2 retries), timeout timer, and onWifiOnChanged
assert(/Process\s*\{[\s\S]*?id:\s*rescan[\s\S]*?stderr:\s*StdioCollector\s*\{/.test(src),
    "Welcome.qml rescan Process must attach a StdioCollector to stderr");
assert(/Timer\s*\{[\s\S]*?id:\s*rescanRetryTimer[\s\S]*?interval:\s*1500/.test(src),
    "Welcome.qml must define rescanRetryTimer (1500 ms)");
assert(/Timer\s*\{[\s\S]*?id:\s*wifiEnableTimer[\s\S]*?interval:\s*3500/.test(src),
    "Welcome.qml must define wifiEnableTimer (3500 ms)");
assert(/Connections\s*\{[\s\S]*?target:\s*Sys[\s\S]*?function onWifiOnChanged\(\)/.test(src),
    "Welcome.qml must listen to Sys.onWifiOnChanged to clear enable state and trigger rescan");
assert(/root\.stepKey === "wifi" && Sys\.hasWifi && Sys\.wifiOn/.test(src),
    "Welcome.qml onStepKeyChanged must only rescan when Sys.wifiOn is true");

// Execute _formatRescanError, wifiEnableTimer, onWifiOnChanged, and rescan onExited retry state machine
const fmtMatch = src.match(/function _formatRescanError\(rawText\)\s*\{([\s\S]*?)\n    \}/);
assert(fmtMatch, "Welcome.qml must define _formatRescanError(rawText)");
String.prototype.arg = function (x) { return this.replace("%1", String(x)); };
const qsTrStub = (s) => s;
const formatRescanErr = new Function("qsTr", "rawText", fmtMatch[1]);
assert.strictEqual(formatRescanErr(qsTrStub, "Error: Scanning not allowed\nline2"),
    "Could not scan for networks: Scanning not allowed");
assert.strictEqual(formatRescanErr(qsTrStub, "   "),
    "Could not scan for networks. Try Scan again.");

// Verify wifiEnableTimer timeout surfaces inline error when radio stays off
const enableTimerMatch = src.match(/id:\s*wifiEnableTimer[\s\S]*?onTriggered:\s*\{([\s\S]*?)\n        \}/);
assert(enableTimerMatch, "Welcome.qml wifiEnableTimer must define onTriggered");
const runEnableTimeout = new Function("root", "Sys", "qsTr", enableTimerMatch[1]);
const timeoutRoot = { wifiEnabling: true, wifiEnableError: "" };
runEnableTimeout(timeoutRoot, { hasWifi: true, wifiOn: false }, qsTrStub);
assert.strictEqual(timeoutRoot.wifiEnabling, false, "wifiEnableTimer timeout must clear wifiEnabling");
assert(/hardware Wi-Fi switch|Airplane mode/i.test(timeoutRoot.wifiEnableError),
    "wifiEnableTimer timeout must explain hardware switch / Airplane mode");

// Verify Sys.onWifiOnChanged stops timer, clears enable state, and triggers rescan
const wifiConnMatch = src.match(/function onWifiOnChanged\(\)\s*\{([\s\S]*?)\n        \}/);
assert(wifiConnMatch, "Welcome.qml must define Sys.onWifiOnChanged handler");
const runWifiOnChanged = new Function("root", "Sys", "wifiEnableTimer", "rescanRetryTimer", wifiConnMatch[1]);
let enableStopped = 0, rescansStarted = 0;
const connRoot = {
    shown: true, stepKey: "wifi", wifiEnabling: true, wifiEnableError: "old",
    wifiScanRetries: 2, wifiScanError: "err", _rescanRestartPending: false, _rescanFailed: false,
    startWifiRescan(reset) { if (reset) rescansStarted++; }
};
runWifiOnChanged(connRoot, { hasWifi: true, wifiOn: true },
    { stop() { enableStopped++; } }, { stop() {} });
assert.strictEqual(enableStopped, 1, "onWifiOnChanged(true) must stop wifiEnableTimer");
assert.strictEqual(connRoot.wifiEnabling, false, "onWifiOnChanged(true) must clear wifiEnabling");
assert.strictEqual(connRoot.wifiEnableError, "", "onWifiOnChanged(true) must clear wifiEnableError");
assert.strictEqual(rescansStarted, 1, "onWifiOnChanged(true) on wifi step must call startWifiRescan(true)");

const rescanBlock = src.match(/id:\s*rescan[\s\S]*?onExited:\s*function\s*\(code\)\s*\{([\s\S]*?)\n        \}/);
assert(rescanBlock, "Welcome.qml rescan must define onExited(code)");
const runRescanExit = new Function("root", "Sys", "rescan", "rescanErr", "rescanRetryTimer", "code", rescanBlock[1]);
let retryCount = 0;
const rRoot = {
    shown: true, stepKey: "wifi", wifiScanRetries: 0, wifiScanMaxRetries: 2,
    wifiScanError: "", _rescanStderr: "Error: Device not ready", _rescanRestartPending: false, _rescanFailed: false,
    _formatRescanError(t) { return formatRescanErr(qsTrStub, t); }
};
const rSys = { hasWifi: true, wifiOn: true };
const rProc = { running: false };
const rErr = { text: "" };
const rTimer = { restart() { retryCount++; } };
runRescanExit(rRoot, rSys, rProc, rErr, rTimer, 10);
assert.strictEqual(retryCount, 1, "first rescan failure must schedule retry 1");
assert.strictEqual(rRoot.wifiScanError, "", "error must stay hidden while retries remain");
runRescanExit(rRoot, rSys, rProc, rErr, rTimer, 10);
assert.strictEqual(retryCount, 2, "second rescan failure must schedule retry 2");
assert.strictEqual(rRoot.wifiScanError, "", "error must stay hidden while retries remain");
runRescanExit(rRoot, rSys, rProc, rErr, rTimer, 10);
assert.strictEqual(retryCount, 2, "third rescan failure must not exceed max 2 retries");
assert.strictEqual(rRoot.wifiScanError, "Could not scan for networks: Device not ready",
    "exhausted retries must surface concise stderr message");
runRescanExit(rRoot, rSys, rProc, rErr, rTimer, 0);
assert.strictEqual(rRoot.wifiScanRetries, 0, "rescan success must reset retry counter");
assert.strictEqual(rRoot.wifiScanError, "", "rescan success must clear scan error");

// 3f. Verify nameField does NOT bind text declaratively, uses onEdited + onDocChanged + flush, and trims avatar initials
const cYouMatch = src.match(/id:\s*cYou([\s\S]*?)\n    Component\s*\{/);
assert(cYouMatch, "Welcome.qml must define cYou component");
const cYou = cYouMatch[1];
const nameFieldMatch = cYou.match(/SetField\s*\{\s*\n\s*id:\s*nameField([\s\S]*?)\n                    \}/);
assert(nameFieldMatch, "Welcome.qml cYou must define nameField");
const nf = nameFieldMatch[1];
assert(!/^\s*text\s*:/m.test(nf), "nameField must NOT declaratively bind text: while editing");
assert(/Component\.onCompleted:\s*nameField\.text\s*=\s*SettingsStore\.stringValue\("account_display_name",\s*""\)/.test(nf),
    "nameField must initialize text in Component.onCompleted");
assert(/onEdited:\s*function\s*\(t\)\s*\{\s*SettingsStore\.setValue\("account_display_name",\s*t\.trim\(\)\);\s*\}/.test(nf),
    "nameField must persist trimmed text via onEdited");
assert(/Connections\s*\{[\s\S]*?target:\s*SettingsStore[\s\S]*?function onDocChanged\(\)[\s\S]*?if\s*\(!nameField\.editing\)/.test(nf),
    "nameField must sync external SettingsStore doc changes only when !nameField.editing");
assert(/onAccepted:\s*SettingsStore\.flush\(\)/.test(nf), "nameField must flush SettingsStore onAccepted");

// Avatar initial with whitespace-only text must fall back to root.userName, never blank
const initMatch = cYou.match(/initials:\s*\{([\s\S]*?)\n                        \}/);
assert(initMatch, "Welcome.qml SetAvatar must define trimmed initials binding");
const evalInit = new Function("nameField", "root", initMatch[1]);
assert.strictEqual(evalInit({ text: "   " }, { userName: "alice" }), "A", "whitespace-only name must fall back to userName initial");
assert.strictEqual(evalInit({ text: "  zoe  " }, { userName: "alice" }), "Z", "leading spaces must be trimmed for avatar initial");
assert.strictEqual(evalInit({ text: "" }, { userName: "" }), "?", "empty name and userName must fall back to '?'");

// Take the tour flushes SettingsStore too
const cDoneMatch = src.match(/id:\s*cDone([\s\S]*?)\n    IpcHandler\s*\{/);
assert(cDoneMatch && /onClicked:\s*\{\s*SettingsStore\.flush\(\);\s*root\.writeFlag\("finished"\);\s*Bus\.openTour\(\);\s*\}/.test(cDoneMatch[1]),
    "Take the tour button must call SettingsStore.flush()");
assert(/Keys\.onReturnPressed:\s*root\.setFace\(pt\.modelData\)\s*\n\s*Keys\.onEnterPressed:\s*root\.setFace\(pt\.modelData\)/.test(src),
    "Picture picker tiles must handle both Return and keypad Enter");
assert(/Keys\.onReturnPressed:\s*root\.applyWall\(wt\.modelData\)\s*\n\s*Keys\.onEnterPressed:\s*root\.applyWall\(wt\.modelData\)/.test(src),
    "Wallpaper picker tiles must handle both Return and keypad Enter");
JS
then
    ok "Welcome.qml Wi-Fi recovery/retry, nameField editing/flush, avatar initial, and keyboard guards pass"
else
    fail "Welcome.qml behavioral checks failed"
fi

# ── 4. Launcher.qml & FlyCard.qml account_display_name wiring ───────────────

if node - "${ROOT}/quickshell/Launcher.qml" "${ROOT}/quickshell/FlyCard.qml" <<'JS'
const fs = require("fs");
const assert = require("assert");

const launcherSrc = fs.readFileSync(process.argv[2], "utf8");
const flySrc = fs.readFileSync(process.argv[3], "utf8");

// 4a. Launcher.qml displayName + loginName separation + helloAt()
assert(/readonly property string loginName:/.test(launcherSrc), "Launcher.qml must keep loginName separate");
assert(/readonly property string homeDir:\s*Quickshell\.env\("HOME"\)\s*\|\|\s*\("\/home\/"\s*\+\s*root\.loginName\)/.test(launcherSrc),
    "Launcher.qml homeDir must use root.loginName, never displayName");

const lDispMatch = launcherSrc.match(/readonly property string displayName:\s*\{([\s\S]*?)\n    \}/);
assert(lDispMatch, "Launcher.qml must define displayName binding");
const evalLauncherDisplay = new Function("SettingsStore", "root", lDispMatch[1]);

const helloMatch = launcherSrc.match(/function helloAt\(h,\s*minute\)\s*\{([\s\S]*?)\n    \}/);
assert(helloMatch, "Launcher.qml must define helloAt(h, minute)");
const evalHelloAt = new Function("root", "qsTr", "h", "minute", helloMatch[1]);

const mkStore = (val) => ({
    stringValue(k, fb) {
        assert.strictEqual(k, "account_display_name");
        return val === undefined || val === null ? fb : String(val);
    }
});
const qsTrStub = (s) => ({ arg(x) { return s.replace("%1", x); } });

// Custom display name
assert.strictEqual(evalLauncherDisplay(mkStore("Alex"), { loginName: "alice" }), "Alex");
assert.strictEqual(evalLauncherDisplay(mkStore("  Alex Mercer  "), { loginName: "alice" }), "Alex Mercer");
// Fallback when unset or blank
assert.strictEqual(evalLauncherDisplay(mkStore(""), { loginName: "alice" }), "alice");
assert.strictEqual(evalLauncherDisplay(mkStore("   "), { loginName: "alice" }), "alice");
assert.strictEqual(evalLauncherDisplay(mkStore(undefined), { loginName: "alice" }), "alice");

// Greeting uses displayName
assert.strictEqual(evalHelloAt({ displayName: "Alex" }, qsTrStub, 9, 0), "Good morning, Alex");
assert.strictEqual(evalHelloAt({ displayName: "Alex" }, qsTrStub, 2, 20), "Late night, Alex");
assert.strictEqual(evalHelloAt({ displayName: "alice" }, qsTrStub, 19, 0), "Good evening, alice");

// userName exposes displayName for StartCard & StMasthead
assert(/readonly property string userName:\s*root\.displayName/.test(launcherSrc),
    "Launcher.qml userName must bind to root.displayName");

// 4b. FlyCard.qml displayName + PlainText rendering + fallback
assert(/component T:\s*Text\s*\{\s*\n\s*textFormat:\s*Text\.PlainText/.test(flySrc),
    "FlyCard.qml T component must enforce Text.PlainText");

const fDispMatch = flySrc.match(/readonly property string displayName:\s*\{([\s\S]*?)\n    \}/);
assert(fDispMatch, "FlyCard.qml must define displayName binding");
const evalFlyDisplay = new Function("SettingsStore", "fly", fDispMatch[1]);

const mkFly = (hostUser) => ({
    h(k, fb) { return k === "userName" && hostUser !== undefined ? hostUser : fb; }
});

assert.strictEqual(evalFlyDisplay(mkStore("Alex"), mkFly("alice")), "Alex");
assert.strictEqual(evalFlyDisplay(mkStore("  Sam  "), mkFly("alice")), "Sam");
assert.strictEqual(evalFlyDisplay(mkStore(""), mkFly("alice")), "alice");
assert.strictEqual(evalFlyDisplay(mkStore("   "), mkFly("alice")), "alice");
assert.strictEqual(evalFlyDisplay(mkStore(""), mkFly("")), "");
assert.strictEqual(evalFlyDisplay(mkStore(undefined), mkFly(undefined)), "");

assert(/id:\s*whoName;[^\n]*text:\s*fly\.displayName\s*\|\|\s*"…"/.test(flySrc),
    "FlyCard.qml whoName must bind to fly.displayName with fallback");
const initialMatches = flySrc.match(/text:\s*\(fly\.displayName\s*\|\|\s*"\?"\)\.charAt\(0\)\.toUpperCase\(\)/g) || [];
assert.strictEqual(initialMatches.length, 2, "FlyCard.qml must use fly.displayName for both bleed and classic avatar initials");
JS
then
    ok "Launcher.qml and FlyCard.qml account_display_name wiring and fallbacks pass"
else
    fail "Launcher.qml / FlyCard.qml account_display_name checks failed"
fi

# ── 5. StartCard.qml & StMasthead.qml PlainText + overflow protection ───────

if node - "${ROOT}/quickshell/StartCard.qml" "${ROOT}/quickshell/start/StMasthead.qml" <<'JS'
const fs = require("fs");
const assert = require("assert");

const startSrc = fs.readFileSync(process.argv[2], "utf8");
const mastSrc = fs.readFileSync(process.argv[3], "utf8");

// 5a. StartCard.qml greet PlainText + account bounded width + elide
const greetMatch = startSrc.match(/Text\s*\{\s*\n\s*id:\s*greet([\s\S]*?)\n\s*\}/);
assert(greetMatch, "StartCard.qml must define greet Text");
assert(/textFormat:\s*Text\.PlainText/.test(greetMatch[1]), "StartCard.qml greet must set textFormat: Text.PlainText");
assert(/elide:\s*Text\.ElideRight/.test(greetMatch[1]), "StartCard.qml greet must elide long display names");

assert(/id:\s*footRow/.test(startSrc), "StartCard.qml footer buttons Row must have id: footRow");
assert(/id:\s*account[\s\S]*?width:\s*Math\.min\(Math\.max\(Theme\.s10 \+ Theme\.s8,\s*footer\.width - footRow\.width - Theme\.s4\)/.test(startSrc),
    "StartCard.qml account.width must be capped so it cannot collide with footRow");
assert(/id:\s*acctCol[\s\S]*?width:\s*Math\.max\(0,\s*account\.width - Theme\.s10 - Theme\.s4 \* 2\)/.test(startSrc),
    "StartCard.qml account inner Column must bound its width");
assert(/id:\s*nameText;\s*width:\s*acctCol\.width;\s*elide:\s*Text\.ElideRight;\s*textFormat:\s*Text\.PlainText/.test(startSrc),
    "StartCard.qml nameText must bind width, elide right, and render PlainText");
assert(/id:\s*hostText;\s*width:\s*acctCol\.width;\s*elide:\s*Text\.ElideRight;\s*textFormat:\s*Text\.PlainText/.test(startSrc),
    "StartCard.qml hostText must bind width, elide right, and render PlainText");

// 5b. StMasthead.qml bounded idTile + elided PlainText tTitle
assert(/id:\s*idTile[\s\S]*?Layout\.maximumWidth:\s*stRoot\.maxChipW/.test(mastSrc),
    "StMasthead.qml idTile must cap Layout.maximumWidth");
const tTitleMatch = mastSrc.match(/Text\s*\{\s*\n\s*id:\s*tTitle([\s\S]*?)\n\s*\}/);
assert(tTitleMatch, "StMasthead.qml must define tTitle Text");
assert(/textFormat:\s*Text\.PlainText/.test(tTitleMatch[1]), "StMasthead.qml tTitle must render PlainText");
assert(/elide:\s*Text\.ElideRight/.test(tTitleMatch[1]), "StMasthead.qml tTitle must elide right");
assert(/Layout\.fillWidth:\s*true/.test(tTitleMatch[1]), "StMasthead.qml tTitle must set Layout.fillWidth: true");
assert(/Layout\.maximumWidth:/.test(tTitleMatch[1]), "StMasthead.qml tTitle must set Layout.maximumWidth");
JS
then
    ok "StartCard.qml and StMasthead.qml PlainText and 40-char displayName overflow bounds pass"
else
    fail "StartCard.qml / StMasthead.qml PlainText or overflow checks failed"
fi

echo "SUMMARY: ${PASS} passed, ${FAIL} failed"
[[ "${FAIL}" -eq 0 ]]
