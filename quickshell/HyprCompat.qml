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
    function _configStmts(map) {
        let out = "local function keep(k, c) local g = hl.get_config(k) "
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
        return out;
    }
    function configLua(map) {
        return "local e = {} " + compat._configStmts(map) + "if #e > 0 then error(table.concat(e, ' | ')) end";
    }

    // ── keywords that are FUNCTIONS in 0.57, not options ────────────────
    // Phase 10 (2026-11-30): `keyword monitor …` (Settings › Display apply / undo) and `keyword animation …`
    // (Rooms) went through `configLua` as if they were options, so they failed on 0.57. The forms below are
    // the same ones the Lua config's own loader uses (lua/nyxus/lib.lua apply_monitor; the hl.animation rows).
    readonly property var _monExtra: ({ transform: 1, vrr: 1, bitdepth: 1, mirror: 1, cm: 1, sdrbrightness: 1, sdrsaturation: 1 })
    function _num(s) { return /^[-+]?(\d+\.?\d*|\.\d+)$/.test(String(s)) ? String(s) : luaStr(s); }
    // "NAME,MODE,POS,SCALE[,extra,value …]" | "NAME,disable"  ->  { …table… } for hl.monitor, or "" if unreadable
    function monitorTable(spec) {
        const p = String(spec).split(",").map(function (s) { return s.trim(); });
        if (p.length === 2 && (p[1] === "disable" || p[1] === "disabled"))
            return "{ output = " + luaStr(p[0]) + ", disabled = true }";
        if (p.length < 4) return "";
        let o = "{ output = " + luaStr(p[0]) + ", mode = " + luaStr(p[1]) + ", position = " + luaStr(p[2])
              + ", scale = " + compat._num(p[3]);
        for (let i = 4; i + 1 < p.length; i += 2)
            if (compat._monExtra[p[i]]) o += ", " + p[i] + " = " + compat._num(p[i + 1]);
        return o + " }";
    }
    // "workspaces, 1, 2, nyx-glass, slidefade 15%"  ->  { leaf = …, enabled = …, speed, bezier, style }
    function animationTable(v) {
        const p = String(v).split(",").map(function (s) { return s.trim(); });
        if (p.length < 2 || p[0] === "") return "";
        let o = "{ leaf = " + luaStr(p[0]) + ", enabled = " + (/^(1|true|yes|on)$/i.test(p[1]) ? "true" : "false");
        if (p.length > 2 && p[2] !== "") o += ", speed = " + compat._num(p[2]);
        if (p.length > 3 && p[3] !== "") o += ", bezier = " + luaStr(p[3]);
        if (p.length > 4 && p.slice(4).join(",").trim() !== "") o += ", style = " + luaStr(p.slice(4).join(",").trim());
        return o + " }";
    }
    function _callStmt(fn, table) {
        return table === "" ? "" : "local ok, m = pcall(" + fn + ", " + table + ") if not ok then e[#e + 1] = tostring(m) end ";
    }

    // ── touchpad gestures (W2-32) ────────────────────────────────────────
    // `gesture` is a config keyword that only ADDS: a second gesture on the same fingers and direction is
    // refused ("overshadowed"), so a slot is changed by unsetting it first. Callers write the 0.56 form and
    // batchCommand translates it for 0.57.
    // g = { fingers, dir, action: "workspace" | "exec", command }   on = false builds the unset line.
    // A command may not hold ";" (batch separator) or "," (the gesture line's own separator).
    function gestureKeyword(g, on) {
        const head = "keyword gesture " + g.fingers + ", " + g.dir + ", ";
        if (!on) return head + "unset";
        return head + (g.action === "exec" ? "dispatcher, exec, " + g.command : g.action);
    }
    // "3, up, dispatcher, exec, cmd" | "4, horizontal, workspace" | "3, up, unset" -> one pcall'd hl.gesture, or ""
    function gestureStmt(spec) {
        const p = String(spec).split(",").map(function (s) { return s.trim(); });
        const n = parseInt(p[0], 10);
        const act = p.length > 2 ? p[2] : "";
        const head = "{ fingers = " + n + ", direction = " + luaStr(p[1] || "") + ", action = ";
        if (n > 1 && act === "unset")
            // unsetting an empty slot is the normal case: not added to e, so it cannot fail the chunk (the
            // compositor still words the refusal in eval's reply, which nothing reads; no banner)
            return "pcall(hl.gesture, " + head + "\"unset\" }) ";
        if (n > 1 && act === "workspace")
            return compat._callStmt("hl.gesture", head + "\"workspace\" }");
        if (n > 1 && act === "dispatcher" && p[3] === "exec" && p.length > 4)
            return compat._callStmt("hl.gesture", head + "function() hl.exec_cmd(" + luaStr(p.slice(4).join(", ")) + ") end }");
        console.warn("HyprCompat: no 0.57 translation for gesture '" + spec + "'");
        return "";
    }

    // "keyword a:b v ; keyword env X,Y ; keyword monitor … ; dispatch workspace 3 ; setcursor t 24" -> argv for Process.
    // On 0.57 every keyword becomes ONE `eval` chunk (options, env, monitors, animations, gestures, each pcall'd) and
    // every `dispatch <legacy>` part is translated by toLua (it was passed through as-is before Phase 10, so a batch
    // that mixed both — Rooms — failed there).
    function batchCommand(batch) {
        if (!compat.lua)
            return ["hyprctl", "--batch", batch];
        const opts = {}, rest = [];
        let env = "", calls = "";
        for (const raw of String(batch).split(";")) {
            const part = raw.trim();
            if (part === "") continue;
            const d = /^dispatch\s+(.*)$/.exec(part);
            if (d) { rest.push("dispatch " + compat.toLua(d[1])); continue; }
            const m = /^keyword\s+(\S+)\s*(.*)$/.exec(part);
            if (!m) { rest.push(part); continue; }
            if (m[1] === "env") {
                const i = m[2].indexOf(",");
                env += "hl.env(" + luaStr(m[2].slice(0, i).trim()) + ", " + luaStr(m[2].slice(i + 1).trim()) + ") ";
            } else if (m[1] === "monitor") {
                calls += compat._callStmt("hl.monitor", compat.monitorTable(m[2]));
            } else if (m[1] === "animation") {
                calls += compat._callStmt("hl.animation", compat.animationTable(m[2]));
            } else if (m[1] === "gesture") {
                calls += compat.gestureStmt(m[2]);
            } else {
                opts[m[1]] = m[2];
            }
        }
        const body = calls + (Object.keys(opts).length ? compat._configStmts(opts) : "");
        const lua = (env + (body !== "" ? "local e = {} " + body + "if #e > 0 then error(table.concat(e, ' | ')) end" : "")).trim();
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
    // The same, as an argv for a detached process (the Power menu's Log out: the shell may be gone before an
    // in-process dispatch would return). Phase 10: Log out ran a raw `hyprctl dispatch exit`, dead on 0.57.
    function dispatchArgv(legacy) {
        return ["hyprctl", "dispatch", compat.lua ? compat.toLua(legacy) : String(legacy)];
    }
}
