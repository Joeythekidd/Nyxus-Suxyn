pragma Singleton
// HyprCompat — one place where the shell learns which Hyprland it runs on.
//
// Hyprland 0.57 removed the `keyword` IPC request and turned `dispatch` into
// "evaluate this Lua dispatcher" (`dispatch hl.dsp.focus({ workspace = 3 })`).
// Hyprland 0.56.2 — the pinned build every NYXUS machine runs today — only
// understands the old forms. Everything in the shell that talks to the
// compositor directly goes through here so it works on BOTH:
//
//   HyprCompat.dispatch("workspace 3")         instead of Hyprland.dispatch(...)
//   HyprCompat.batchCommand("keyword a b ; …") instead of ["hyprctl","--batch",…]
//   HyprCompat.configLua({ "general.col.active_border": "rgba(..) 45deg" })
//
// Detection: NYXUS_HYPR_LUA=1 is exported by nyxus-session-start-lua (the
// "Nyxus (new Hyprland)" session), so the answer is right from the first
// frame; `hyprctl version -j` then confirms it (and corrects it if a session
// was started some other way). Until confirmed, the env value is used.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: compat

    // true on Hyprland >= 0.57 (Lua config API)
    property bool lua: Quickshell.env("NYXUS_HYPR_LUA") === "1"
    property string version: ""
    property bool confirmed: false

    Process {
        id: probe
        running: true
        command: ["hyprctl", "version", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const v = JSON.parse(String(this.text)).version || "";
                    const m = /^(\d+)\.(\d+)/.exec(v);
                    if (m) {
                        compat.version = v;
                        compat.lua = (+m[1] > 0) || (+m[2] >= 57);
                        compat.confirmed = true;
                    }
                } catch (e) {
                    console.warn("HyprCompat: could not read hyprctl version — " + e);
                }
            }
        }
    }

    // ── Lua literals ─────────────────────────────────────────────────────
    function luaStr(s) {
        return "\"" + String(s).replace(/\\/g, "\\\\").replace(/"/g, "\\\"").replace(/\n/g, "\\n") + "\"";
    }
    // `keyword` values arrive as text; type them the way hyprlang did.
    function luaValue(v) {
        const s = String(v).trim();
        if (/^(true|yes|on)$/i.test(s)) return "true";
        if (/^(false|no|off)$/i.test(s)) return "false";
        if (/^[-+]?(\d+\.?\d*|\.\d+)$/.test(s)) return s;
        // gradient: "rgba(a) rgba(b) 45deg" -> { colors = {...}, angle = 45 }
        const toks = s.split(/\s+/);
        const cols = toks.filter(t => /^(rgba?\([^)]*\)|0x[0-9a-fA-F]{8})$/.test(t));
        if (cols.length > 0 && cols.length === toks.filter(t => !/deg$/.test(t)).length) {
            const ang = toks.filter(t => /deg$/.test(t)).map(t => t.slice(0, -3));
            if (cols.length === 1 && ang.length === 0) return luaStr(cols[0]);
            return "{ colors = { " + cols.map(luaStr).join(", ") + " }"
                 + (ang.length ? ", angle = " + ang[0] : "") + " }";
        }
        return luaStr(s);
    }
    readonly property var _renames: ({ "input.touchpad.tap-to-click": "input.touchpad.tap_to_click" })
    function _key(k) {
        const d = String(k).replace(/:/g, ".");
        return compat._renames[d] || d;
    }

    // { "a.b.c": value, ... } -> one Lua chunk. Each key is applied on its own
    // (pcall), exactly like the keywords of a 0.56 --batch: one bad value does
    // not stop the others, and the errors still reach stderr.
    // No ';' anywhere, so the chunk can also ride a hyprctl --batch.
    // A single colour sent to a gradient option keeps the gradient's current
    // angle, because that is what hyprlang did (it updated gradients in place).
    function configLua(map) {
        let out = "local e = {} "
                + "local function keep(k, c) local g = hl.get_config(k) "
                + "if type(g) == 'table' and g.angle then return { colors = { c }, angle = math.floor(g.angle + 0.5) } end "
                + "return c end ";
        for (const k in map) {
            const key = compat._key(k);
            let v = compat.luaValue(map[k]);
            if (/^"(rgba?\([^)]*\)|0x[0-9a-fA-F]{8})"$/.test(v))
                v = "keep(" + luaStr(key) + ", " + v + ")";
            out += "local ok, m = pcall(hl.config, { [" + luaStr(key) + "] = " + v + " }) "
                 + "if not ok then e[#e + 1] = tostring(m) end ";
        }
        return out + "if #e > 0 then error(table.concat(e, ' | ')) end";
    }

    // "keyword a:b v ; keyword env X,Y ; setcursor t 24" -> argv for Process
    function batchCommand(batch) {
        if (!compat.lua)
            return ["hyprctl", "--batch", batch];
        const opts = {}, rest = [];
        let env = "";
        for (const raw of String(batch).split(";")) {
            const part = raw.trim();
            if (part === "") continue;
            const m = /^keyword\s+(\S+)\s*(.*)$/.exec(part);
            if (!m) { rest.push(part); continue; }
            if (m[1] === "env") {
                const i = m[2].indexOf(",");
                env += "hl.env(" + luaStr(m[2].slice(0, i).trim()) + ", " + luaStr(m[2].slice(i + 1).trim()) + ") ";
            } else {
                opts[m[1]] = m[2];
            }
        }
        const lua = (env + (Object.keys(opts).length ? compat.configLua(opts) : "")).trim();
        const parts = (lua !== "" ? ["eval " + lua] : []).concat(rest);
        return ["hyprctl", "--batch", parts.join(" ; ")];
    }

    // ── dispatch ─────────────────────────────────────────────────────────
    function _ws(a) { return /^-?\d+$/.test(a) ? a : luaStr(a); }
    function _splitSel(a) {
        const i = a.lastIndexOf(",");
        if (i >= 0 && /^\s*(address|class|title|pid|tag|activewindow)\b/.test(a.slice(i + 1)))
            return [a.slice(0, i).trim(), a.slice(i + 1).trim()];
        return [a.trim(), ""];
    }
    function _win(sel) { return sel === "" ? "" : ", window = " + luaStr(sel); }

    // Legacy dispatcher text -> Lua dispatcher expression (0.57). Covers every
    // form the shell sends; anything else is passed through unchanged and the
    // compositor reports it.
    function toLua(legacy) {
        const s = String(legacy).trim();
        if (s.indexOf("hl.") === 0) return s;
        const sp = s.indexOf(" ");
        const name = sp < 0 ? s : s.slice(0, sp);
        const arg = sp < 0 ? "" : s.slice(sp + 1).trim();
        switch (name) {
        case "workspace":
            return "hl.dsp.focus({ workspace = " + compat._ws(arg) + " })";
        case "movetoworkspace":
        case "movetoworkspacesilent": {
            const p = compat._splitSel(arg);
            // 0.57 ignores `silent`; `follow = false` is what keeps focus (tested nested)
            return "hl.dsp.window.move({ workspace = " + compat._ws(p[0])
                 + (name === "movetoworkspacesilent" ? ", follow = false" : "") + compat._win(p[1]) + " })";
        }
        case "focuswindow":
            return "hl.dsp.focus({ window = " + luaStr(arg) + " })";
        case "closewindow":
            return "hl.dsp.window.close({ window = " + luaStr(arg) + " })";
        case "killactive":
            return "hl.dsp.window.close()";
        case "togglefloating":
            return "hl.dsp.window.float({ action = \"toggle\"" + compat._win(arg) + " })";
        case "fullscreen":
            return "hl.dsp.window.fullscreen({ mode = \"" + (arg === "1" ? "maximized" : "fullscreen") + "\" })";
        case "togglespecialworkspace":
            return "hl.dsp.workspace.toggle_special(" + luaStr(arg) + ")";
        case "exec":
            return "hl.dsp.exec_cmd(" + luaStr(arg) + ")";
        case "exit":
            return "hl.dsp.exit()";
        case "pin":
            return "hl.dsp.window.pin(" + (arg === "" ? "" : "{ window = " + luaStr(arg) + " }") + ")";
        case "bringactivetotop":
            return "hl.dsp.window.bring_to_top()";
        }
        console.warn("HyprCompat: no 0.57 translation for dispatcher '" + name + "', sending as-is");
        return s;
    }

    function dispatch(legacy) {
        Hyprland.dispatch(compat.lua ? compat.toLua(legacy) : legacy);
    }
}
