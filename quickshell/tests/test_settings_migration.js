// node tests/test_settings_migration.js — SettingsSchema.js & SettingsStore.qml:
// schema upgrades (v1..v4 -> v5), rule coercion, idempotence, future-version safety,
// and synchronous backup-before-migrate + byte-for-byte rollback in an isolated temp dir.
"use strict";

const fs = require("fs");
const path = require("path");
const os = require("os");
const vm = require("vm");

const ROOT = path.resolve(__dirname, "..");
const SCHEMA_PATH = path.join(ROOT, "SettingsSchema.js");
const STORE_PATH = path.join(ROOT, "SettingsStore.qml");

function loadSchema(customConsole) {
    const src = fs.readFileSync(SCHEMA_PATH, "utf8").replace(/^\.pragma library/m, "");
    const ctx = { console: customConsole || console };
    vm.createContext(ctx);
    vm.runInContext(src, ctx);
    return ctx;
}

const ctx = loadSchema();

let passes = 0;
let fails = 0;

function canon(v) {
    if (Array.isArray(v))
        return v.map(canon);
    if (v && typeof v === "object") {
        const out = {};
        for (const k of Object.keys(v).sort())
            out[k] = canon(v[k]);
        return out;
    }
    return v;
}

function ok(cond, msg) {
    if (cond) {
        passes++;
    } else {
        console.error("FAIL", msg);
        fails++;
    }
}

function eq(a, b, msg) {
    const sa = JSON.stringify(canon(a));
    const sb = JSON.stringify(canon(b));
    const sameKeys =
        (!a || typeof a !== "object" || Array.isArray(a) || !b || typeof b !== "object" || Array.isArray(b))
        || (JSON.stringify(Object.keys(a).sort()) === JSON.stringify(Object.keys(b).sort()));
    if (sa === sb && sameKeys) {
        passes++;
    } else {
        console.error("FAIL", msg, sa, "!=", sb);
        fails++;
    }
}

function absent(obj, key, msg) {
    const has = (key in obj) || Object.prototype.hasOwnProperty.call(obj, key);
    if (!has) {
        passes++;
    } else {
        console.error("FAIL", msg, "expected key absent, found", key, "=", JSON.stringify(obj[key]));
        fails++;
    }
}

// ---- 1. Schema table integrity & versionOf() ----
eq(ctx.CURRENT, 5, "schema CURRENT is 5");
eq(ctx.VERSION_KEY, "schema_version", "VERSION_KEY is schema_version");
eq(ctx.TABLE.current, 5, "TABLE.current is 5");
eq(ctx.TABLE.migrations.map(m => `${m.from}->${m.to}`), ["1->2", "2->3", "3->4", "4->5"], "contiguous migration chain 1->2->3->4->5");

eq(ctx.versionOf(undefined), 1, "versionOf undefined -> 1");
eq(ctx.versionOf(null), 1, "versionOf null -> 1");
eq(ctx.versionOf("str"), 1, "versionOf non-object -> 1");
eq(ctx.versionOf(42), 1, "versionOf number -> 1");
eq(ctx.versionOf({}), 1, "versionOf missing schema_version -> 1");
eq(ctx.versionOf({ schema_version: 0 }), 1, "versionOf 0 -> 1");
eq(ctx.versionOf({ schema_version: -3 }), 1, "versionOf negative -> 1");
eq(ctx.versionOf({ schema_version: NaN }), 1, "versionOf NaN -> 1");
eq(ctx.versionOf({ schema_version: "bad" }), 1, "versionOf non-numeric string -> 1");
eq(ctx.versionOf({ schema_version: null }), 1, "versionOf null key -> 1");
eq(ctx.versionOf({ schema_version: 1 }), 1, "versionOf 1 -> 1");
eq(ctx.versionOf({ schema_version: "3" }), 3, "versionOf numeric string '3' -> 3");
eq(ctx.versionOf({ schema_version: 4.9 }), 4, "versionOf fractional 4.9 -> floor 4");
eq(ctx.versionOf({ schema_version: 5 }), 5, "versionOf 5 -> 5");
eq(ctx.versionOf({ schema_version: 9 }), 9, "versionOf future 9 -> 9");

// ---- 2. Full v1 (missing schema_version) -> v5 upgrade ----
{
    // 2a. Invalid values across enum, number (min/max/minExclusive), rename->drop, and preserved user keys
    const v1Invalid = {
        swirl_layer: "rose",
        pointer_trail_layer: "magma",
        softpress_material: "obsidian",
        tod_preview: "live",
        material_preview: "cool",
        softpress_gain: 0,           // minExclusive: true -> 0 must drop
        softpress_viscosity: -0.5,   // minExclusive: true -> negative must drop
        hover_give_depth: -0.001,    // min: 0 -> negative must drop
        swirl_control_speed: 0,      // min: 0.15 -> 0 must drop
        ui_font_scale: 1.8,          // renamed in 3->4, then dropped by 0.85..1.40 range
        gtk_theme: "Adwaita-dark",
        gtk_panel_height: 36,
        empty_user_str: "",
        zero_user_num: 0,
        false_user_bool: false,
        nested_user: { enabled: true, tags: ["a", "b"] }
    };
    const snapshot = JSON.stringify(v1Invalid);
    const res = ctx.migrate(v1Invalid);

    eq(JSON.stringify(v1Invalid), snapshot, "migrate() does not mutate input v1 object");
    eq([res.from, res.to, res.needed], [1, 5, true], "v1 invalid upgrades 1 -> 5 with needed=true");
    eq(res.doc.schema_version, 5, "v1 invalid stamped schema_version=5");

    for (const droppedKey of [
        "swirl_layer", "pointer_trail_layer", "softpress_material",
        "tod_preview", "material_preview", "softpress_gain",
        "softpress_viscosity", "hover_give_depth", "swirl_control_speed",
        "ui_font_scale", "font_scale"
    ]) {
        absent(res.doc, droppedKey, `v1 invalid drops ${droppedKey}`);
    }

    eq(res.doc.gtk_theme, "Adwaita-dark", "unknown string key preserved");
    eq(res.doc.gtk_panel_height, 36, "unknown number key preserved");
    eq(res.doc.empty_user_str, "", "unknown empty string key preserved");
    eq(res.doc.zero_user_num, 0, "unknown 0 key preserved");
    eq(res.doc.false_user_bool, false, "unknown false key preserved");
    eq(res.doc.nested_user, { enabled: true, tags: ["a", "b"] }, "unknown nested key preserved");

    // 2b. Empty string tod_preview/material_preview & wrong JS types on numeric keys are dropped (absent = shipped default)
    const v1Types = {
        tod_preview: "",
        material_preview: "",
        softpress_gain: "1.1",
        softpress_viscosity: null,
        hover_give_depth: false,
        font_scale: NaN,
        swirl_control_speed: "0.55"
    };
    const resTypes = ctx.migrate(v1Types);
    for (const k of Object.keys(v1Types))
        absent(resTypes.doc, k, `v1 empty-default/non-number ${k} dropped`);
    eq(resTypes.doc.schema_version, 5, "v1 types gets schema_version=5");

    // 2c. All legal values + inclusive bounds + rename (destination absent) + retired 'glacier' dropped in 4->5
    const v1Valid = {
        swirl_layer: "glacier",         // legal at 1->2, unconditionally retired at 4->5
        pointer_trail_layer: "glacier",
        softpress_material: "jelly",
        tod_preview: "dusk",
        material_preview: "tired",
        softpress_gain: 0.0001,         // > 0
        softpress_viscosity: 0.05,      // > 0
        hover_give_depth: 0,            // >= 0 (inclusive lower bound!)
        swirl_control_speed: 0.15,      // >= 0.15 (inclusive lower bound)
        ui_font_scale: 1.25,            // renamed to font_scale in 3->4 and accepted
        user_note: "keep-me"
    };
    const resValid = ctx.migrate(v1Valid);
    eq([resValid.from, resValid.to, resValid.needed], [1, 5, true], "v1 valid upgrades 1 -> 5");
    absent(resValid.doc, "swirl_layer", "swirl_layer='glacier' still retired unconditionally in 4->5");
    absent(resValid.doc, "ui_font_scale", "ui_font_scale removed after rename");
    eq(resValid.doc, {
        schema_version: 5,
        pointer_trail_layer: "glacier",
        softpress_material: "jelly",
        tod_preview: "dusk",
        material_preview: "tired",
        softpress_gain: 0.0001,
        softpress_viscosity: 0.05,
        hover_give_depth: 0,
        swirl_control_speed: 0.15,
        font_scale: 1.25,
        user_note: "keep-me"
    }, "v1 valid carries legal values, renames ui_font_scale -> font_scale, retires swirl_layer");
    ok(resValid.changes.some(c => c.step === "3->4" && c.action === "rename" && c.key === "ui_font_scale" && c.to === "font_scale"),
       "3->4 rename change recorded");
    ok(resValid.changes.some(c => c.step === "4->5" && c.action === "drop" && c.key === "swirl_layer"),
       "4->5 swirl_layer drop recorded");

    // 2d. Rename when destination font_scale is ALREADY set: destination wins, ui_font_scale dropped
    const resDestSet = ctx.migrate({ ui_font_scale: 1.1, font_scale: 1.35, keep: true });
    absent(resDestSet.doc, "ui_font_scale", "rename conflict drops ui_font_scale");
    eq(resDestSet.doc, { schema_version: 5, font_scale: 1.35, keep: true },
       "rename conflict preserves existing in-range font_scale");
    ok(resDestSet.changes.some(c => c.step === "3->4" && c.action === "drop" && c.key === "ui_font_scale"),
       "rename conflict records drop of ui_font_scale");

    // 2e. Starting at v1 with valid ui_font_scale and out-of-range font_scale:
    // 1->2 drops invalid font_scale first, so 3->4 carries valid ui_font_scale into font_scale
    const resDestBadV1 = ctx.migrate({ ui_font_scale: 1.1, font_scale: 1.9, keep: 1 });
    absent(resDestBadV1.doc, "ui_font_scale", "v1 bad font_scale + good ui_font_scale drops ui_font_scale after rename");
    eq(resDestBadV1.doc, { schema_version: 5, font_scale: 1.1, keep: 1 },
       "v1 1->2 drops invalid font_scale=1.9 first, allowing 3->4 rename of ui_font_scale=1.1");

    // 2f. Empty v1 {} and explicit { schema_version: 1 }
    eq(ctx.migrate({}), { doc: { schema_version: 5 }, from: 1, to: 5, changes: [{ key: "schema_version", action: "set", from: undefined, to: 5 }], needed: true },
       "empty v1 {} upgrades to schema_version=5");
    const resExplicitV1 = ctx.migrate({ schema_version: 1, custom: 42 });
    eq([resExplicitV1.from, resExplicitV1.to, resExplicitV1.needed], [1, 5, true], "explicit schema_version=1 upgrades");
    eq(resExplicitV1.doc, { schema_version: 5, custom: 42 }, "explicit v1 doc migrated");

    // 2g. Direct applyRules() purity check
    const rawStep = { swirl_control_speed: 0.1, stay: "x" };
    const applied = ctx.applyRules(rawStep, ctx.TABLE.migrations[1].rules);
    eq(rawStep, { swirl_control_speed: 0.1, stay: "x" }, "applyRules does not mutate input");
    absent(applied.doc, "swirl_control_speed", "applyRules drops out-of-range swirl_control_speed");
    eq(applied.doc, { stay: "x" }, "applyRules preserves other keys");
}

// ---- 3. Step-by-step upgrades from v2, v3, v4 -> v5 ----
{
    // v2 -> v5 (valid bounds & step skipping 1->2)
    const v2Valid = {
        schema_version: 2,
        swirl_layer: "glacier",
        pointer_trail_layer: "match",
        swirl_control_speed: 1.0, // upper bound inclusive
        ui_font_scale: 1.4,       // upper bound inclusive after rename
        user_v2: "stay"
    };
    const r2 = ctx.migrate(v2Valid);
    eq([r2.from, r2.to, r2.needed], [2, 5, true], "v2 -> v5 metadata");
    absent(r2.doc, "swirl_layer", "v2 -> v5 retires swirl_layer");
    absent(r2.doc, "ui_font_scale", "v2 -> v5 renames ui_font_scale");
    eq(r2.doc, {
        schema_version: 5,
        pointer_trail_layer: "match",
        swirl_control_speed: 1.0,
        font_scale: 1.4,
        user_v2: "stay"
    }, "v2 -> v5 resulting document");
    ok(!r2.changes.some(c => c.step === "1->2"), "v2 -> v5 does not re-run step 1->2");

    // v2 -> v5 with invalid v2/v3 keys and proof 1->2 is skipped
    const r2Bad = ctx.migrate({
        schema_version: 2,
        swirl_control_speed: 1.01,
        ui_font_scale: 0.8,   // renamed to font_scale in 3->4, then dropped by 0.85..1.40 range
        softpress_gain: -9    // belongs to 1->2, must NOT be touched starting from v2
    });
    absent(r2Bad.doc, "swirl_control_speed", "v2 -> v5 drops swirl_control_speed > 1.0");
    absent(r2Bad.doc, "ui_font_scale", "v2 -> v5 drops ui_font_scale");
    absent(r2Bad.doc, "font_scale", "v2 -> v5 drops out-of-range renamed font_scale=0.8");
    eq(r2Bad.doc.softpress_gain, -9, "v2 -> v5 skips 1->2 rules");

    const r2BadFont = ctx.migrate({ schema_version: 2, font_scale: 1.9 });
    absent(r2BadFont.doc, "font_scale", "v2 -> v5 re-checks font_scale=1.9 in 3->4 and drops it");

    // v3 -> v5
    const r3 = ctx.migrate({
        schema_version: 3,
        swirl_layer: "glacier",
        swirl_control_speed: 0.55,
        ui_font_scale: 0.85,
        extra: [1, 2]
    });
    eq([r3.from, r3.to, r3.needed], [3, 5, true], "v3 -> v5 metadata");
    absent(r3.doc, "swirl_layer", "v3 -> v5 drops swirl_layer");
    absent(r3.doc, "ui_font_scale", "v3 -> v5 renames ui_font_scale");
    eq(r3.doc, {
        schema_version: 5,
        swirl_control_speed: 0.55,
        font_scale: 0.85,
        extra: [1, 2]
    }, "v3 -> v5 resulting document");
    ok(!r3.changes.some(c => c.step === "1->2" || c.step === "2->3"), "v3 -> v5 runs only 3->4 and 4->5");

    // v3 -> v5 with both ui_font_scale and font_scale present
    const r3Conflict = ctx.migrate({ schema_version: 3, ui_font_scale: 1.2, font_scale: 0.95 });
    absent(r3Conflict.doc, "ui_font_scale", "v3 -> v5 drops ui_font_scale when font_scale present");
    eq(r3Conflict.doc, { schema_version: 5, font_scale: 0.95 }, "v3 -> v5 keeps existing font_scale");

    // v3 -> v5 with ui_font_scale AND out-of-range font_scale: rename conflict drops ui_font_scale, then range rule drops font_scale
    const r3ConflictBad = ctx.migrate({ schema_version: 3, ui_font_scale: 1.1, font_scale: 1.9, keep: 1 });
    absent(r3ConflictBad.doc, "ui_font_scale", "v3 conflict with bad target drops ui_font_scale");
    absent(r3ConflictBad.doc, "font_scale", "v3 conflict with bad target drops out-of-range font_scale");
    eq(r3ConflictBad.doc, { schema_version: 5, keep: 1 }, "v3 conflict with bad target keeps only unrelated keys");

    // v1 vs v3 when font_scale is invalid null and ui_font_scale is valid 1.25
    const r1NullTarget = ctx.migrate({ ui_font_scale: 1.25, font_scale: null });
    eq(r1NullTarget.doc, { schema_version: 5, font_scale: 1.25 },
       "v1 drops font_scale=null in 1->2, so 3->4 renames ui_font_scale=1.25");
    const r3NullTarget = ctx.migrate({ schema_version: 3, ui_font_scale: 1.25, font_scale: null });
    absent(r3NullTarget.doc, "ui_font_scale", "v3 drops ui_font_scale when font_scale key exists even as null");
    absent(r3NullTarget.doc, "font_scale", "v3 drops invalid font_scale=null after rename check");

    // v4 -> v5
    const r4 = ctx.migrate({
        schema_version: 4,
        swirl_layer: "glacier",
        font_scale: 1.05,
        custom: true
    });
    eq([r4.from, r4.to, r4.needed], [4, 5, true], "v4 -> v5 metadata");
    absent(r4.doc, "swirl_layer", "v4 -> v5 retires swirl_layer");
    eq(r4.doc, { schema_version: 5, font_scale: 1.05, custom: true }, "v4 -> v5 resulting document");
    ok(r4.changes.every(c => !c.step || c.step === "4->5"), "v4 -> v5 runs only 4->5");

    const r4NoSwirl = ctx.migrate({ schema_version: 4, font_scale: 1.15 });
    eq([r4NoSwirl.from, r4NoSwirl.to, r4NoSwirl.needed], [4, 5, true], "v4 -> v5 without swirl_layer still bumps version");
    eq(r4NoSwirl.doc, { schema_version: 5, font_scale: 1.15 }, "v4 -> v5 without swirl_layer preserves keys");
}

// ---- 4. Idempotence & dryRun() ----
{
    const seeds = [
        {},
        { swirl_layer: "rose", ui_font_scale: 1.2, softpress_gain: -1, keep: "a" },
        { schema_version: 2, swirl_control_speed: 0.6, ui_font_scale: 1.8 },
        { schema_version: 3, swirl_layer: "glacier", ui_font_scale: 1.0 },
        { schema_version: 4, swirl_layer: "glacier", font_scale: 1.3 },
        { schema_version: 5, pointer_trail_layer: "glacier", font_scale: 1.1, custom: 99 }
    ];
    for (let i = 0; i < seeds.length; ++i) {
        const first = ctx.migrate(seeds[i]);
        const second = ctx.migrate(first.doc);
        eq([second.from, second.to, second.needed, second.changes.length], [5, 5, false, 0],
           `idempotence seed[${i}]: second migrate reports needed=false`);
        eq(second.doc, first.doc, `idempotence seed[${i}]: doc identical after second migrate`);
    }

    const v1Log = [];
    const v1Input = { swirl_layer: "rose", ui_font_scale: 1.2 };
    const dry1 = ctx.dryRun(v1Input, s => v1Log.push(s));
    eq(v1Input, { swirl_layer: "rose", ui_font_scale: 1.2 }, "dryRun does not mutate input");
    eq(dry1.needed, true, "dryRun returns migration result");
    eq(v1Log[0], "settings schema: version 1 -> 5", "dryRun header line");
    ok(v1Log.some(l => l.includes("1->2 drop swirl_layer")), "dryRun logs 1->2 drop");
    ok(v1Log.some(l => l.includes("3->4 rename ui_font_scale")), "dryRun logs 3->4 rename");

    const v5Log = [];
    ctx.dryRun({ schema_version: 5 }, s => v5Log.push(s));
    eq(v5Log, ["settings schema: version 5 -> 5 (nothing to do)"], "dryRun at current logs nothing to do");

    const captured = [];
    const quietCtx = loadSchema({ info: s => captured.push(s), warn: () => {}, log: () => {} });
    quietCtx.dryRun({ schema_version: 5 });
    eq(captured, ["settings schema: version 5 -> 5 (nothing to do)"], "dryRun default logger uses console.info");
}

// ---- 5. Future schema (schema_version > CURRENT) is NOT downgraded or mangled ----
{
    const futureDoc = {
        schema_version: 6,
        swirl_layer: "aurora",
        ui_font_scale: 2.5,
        softpress_gain: -5,
        font_scale: 3.0,
        future_only: { enabled: true, mode: "v6" }
    };
    const res6 = ctx.migrate(futureDoc);
    eq([res6.from, res6.to, res6.needed, res6.changes.length], [6, 6, false, 0],
       "future schema v6: needed=false, no changes");
    eq(res6.doc, futureDoc, "future schema v6: not downgraded and zero keys mangled/dropped");

    const res99 = ctx.migrate({ schema_version: 99, x: 1 });
    eq([res99.from, res99.to, res99.needed], [99, 99, false], "future schema v99 untouched");
    eq(res99.doc, { schema_version: 99, x: 1 }, "future schema v99 doc identical");
}

// ---- 6. coerce(key, value), ruleFor(key), ruledKeys() ----
{
    // Enum rules
    eq(ctx.coerce("pointer_trail_layer", "match"), "match", "coerce enum legal match");
    eq(ctx.coerce("pointer_trail_layer", "glacier"), "glacier", "coerce enum legal glacier");
    eq(ctx.coerce("pointer_trail_layer", "rose"), "match", "coerce enum retired rose -> match");
    eq(ctx.coerce("pointer_trail_layer", ""), "match", "coerce enum empty -> default");
    eq(ctx.coerce("pointer_trail_layer", 42), "match", "coerce enum non-string -> default");

    for (const mat of ["glass", "smoke", "foam", "rubber", "jelly"])
        eq(ctx.coerce("softpress_material", mat), mat, `coerce softpress_material legal ${mat}`);
    eq(ctx.coerce("softpress_material", "wood"), "glass", "coerce softpress_material typo -> glass");
    eq(ctx.coerce("softpress_material", null), "glass", "coerce softpress_material null -> glass");

    for (const tod of ["day", "dusk", "night"])
        eq(ctx.coerce("tod_preview", tod), tod, `coerce tod_preview legal ${tod}`);
    eq(ctx.coerce("tod_preview", ""), "", "coerce tod_preview '' -> ''");
    eq(ctx.coerce("tod_preview", "live"), "", "coerce tod_preview 'live' -> ''");

    for (const mp of ["tired", "charge", "hot"])
        eq(ctx.coerce("material_preview", mp), mp, `coerce material_preview legal ${mp}`);
    eq(ctx.coerce("material_preview", ""), "", "coerce material_preview '' -> ''");
    eq(ctx.coerce("material_preview", "auto"), "", "coerce material_preview 'auto' -> ''");

    // minExclusive: true (0 MUST fail; tiny positive MUST pass)
    eq(ctx.coerce("softpress_gain", 0), 1.1, "coerce softpress_gain minExclusive 0 -> default 1.1");
    eq(ctx.coerce("softpress_gain", -0), 1.1, "coerce softpress_gain minExclusive -0 -> default 1.1");
    eq(ctx.coerce("softpress_gain", -2), 1.1, "coerce softpress_gain negative -> default 1.1");
    eq(ctx.coerce("softpress_gain", 0.0001), 0.0001, "coerce softpress_gain > 0 accepted");
    eq(ctx.coerce("softpress_gain", 3.5), 3.5, "coerce softpress_gain 3.5 accepted");
    eq(ctx.coerce("softpress_gain", NaN), 1.1, "coerce softpress_gain NaN -> default 1.1");
    eq(ctx.coerce("softpress_gain", "1.1"), 1.1, "coerce softpress_gain string -> default 1.1");

    eq(ctx.coerce("softpress_viscosity", 0), 1.0, "coerce softpress_viscosity minExclusive 0 -> default 1.0");
    eq(ctx.coerce("softpress_viscosity", -0.1), 1.0, "coerce softpress_viscosity negative -> default 1.0");
    eq(ctx.coerce("softpress_viscosity", 0.001), 0.001, "coerce softpress_viscosity > 0 accepted");
    eq(ctx.coerce("softpress_viscosity", true), 1.0, "coerce softpress_viscosity bool -> default 1.0");

    // Inclusive bounds
    eq(ctx.coerce("hover_give_depth", 0), 0, "coerce hover_give_depth inclusive min 0 accepted");
    eq(ctx.coerce("hover_give_depth", 0.04), 0.04, "coerce hover_give_depth 0.04 accepted");
    eq(ctx.coerce("hover_give_depth", -0.0001), 0.025, "coerce hover_give_depth < 0 -> default 0.025");

    eq(ctx.coerce("font_scale", 0.85), 0.85, "coerce font_scale inclusive min 0.85 accepted");
    eq(ctx.coerce("font_scale", 1.40), 1.40, "coerce font_scale inclusive max 1.40 accepted");
    eq(ctx.coerce("font_scale", 1.15), 1.15, "coerce font_scale mid accepted");
    eq(ctx.coerce("font_scale", 0.849), 1.0, "coerce font_scale < 0.85 -> default 1.0");
    eq(ctx.coerce("font_scale", 1.401), 1.0, "coerce font_scale > 1.40 -> default 1.0");
    eq(ctx.coerce("font_scale", Infinity), 1.0, "coerce font_scale Infinity -> default 1.0");
    eq(ctx.coerce("font_scale", -Infinity), 1.0, "coerce font_scale -Infinity -> default 1.0");
    eq(ctx.coerce("font_scale", "1.0"), 1.0, "coerce font_scale string -> default 1.0");

    eq(ctx.coerce("swirl_control_speed", 0.15), 0.15, "coerce swirl_control_speed inclusive min 0.15 accepted");
    eq(ctx.coerce("swirl_control_speed", 1.0), 1.0, "coerce swirl_control_speed inclusive max 1.0 accepted");
    eq(ctx.coerce("swirl_control_speed", 0.149), 0.55, "coerce swirl_control_speed < 0.15 -> default 0.55");
    eq(ctx.coerce("swirl_control_speed", 1.001), 0.55, "coerce swirl_control_speed > 1.0 -> default 0.55");

    // Retired key, rename-source key, and unknown keys pass through untouched
    eq(ctx.ruleFor("swirl_layer"), null, "ruleFor retired swirl_layer is null");
    eq(ctx.coerce("swirl_layer", "rose"), "rose", "coerce retired swirl_layer passes through");
    eq(ctx.coerce("swirl_layer", "glacier"), "glacier", "coerce retired swirl_layer glacier passes through");
    eq(ctx.ruleFor("ui_font_scale"), null, "ruleFor rename-source ui_font_scale is null");
    eq(ctx.coerce("ui_font_scale", 1.8), 1.8, "coerce rename-source ui_font_scale passes through");
    eq(ctx.ruleFor("unknown_user_key"), null, "ruleFor unknown key is null");
    eq(ctx.coerce("unknown_user_key", "custom"), "custom", "coerce unknown string passes through");
    eq(ctx.coerce("unknown_user_key", 123), 123, "coerce unknown number passes through");

    const rk = ctx.ruledKeys();
    ok(!rk.includes("swirl_layer"), "ruledKeys excludes retired swirl_layer");
    for (const expectedKey of [
        "pointer_trail_layer", "softpress_material", "tod_preview", "material_preview",
        "softpress_gain", "softpress_viscosity", "hover_give_depth", "font_scale", "swirl_control_speed"
    ]) {
        ok(rk.includes(expectedKey), `ruledKeys includes ${expectedKey}`);
    }
    eq(new Set(rk).size, rk.length, "ruledKeys has no duplicates");
}

// ---- 7. SettingsStore.qml static guardrails + temp-dir backup & rollback round-trip ----
{
    const storeSrc = fs.readFileSync(STORE_PATH, "utf8");

    function extractBraceBlock(src, startRe) {
        const m = startRe.exec(src);
        if (!m)
            return null;
        const openIdx = src.indexOf("{", m.index);
        if (openIdx < 0)
            return null;
        let depth = 0;
        let quote = "";
        for (let i = openIdx; i < src.length; ++i) {
            const ch = src[i];
            if (quote) {
                if (ch === "\\") { ++i; continue; }
                if (ch === quote) quote = "";
                continue;
            }
            if (ch === '"' || ch === "'") { quote = ch; continue; }
            if (ch === "/" && src[i + 1] === "/") {
                const nl = src.indexOf("\n", i);
                if (nl < 0) break;
                i = nl;
                continue;
            }
            if (ch === "{") depth++;
            else if (ch === "}" && --depth === 0)
                return src.slice(m.index, i + 1);
        }
        return null;
    }

    // Static checks verifying SettingsStore.qml enforces synchronous backup before migration write
    ok(/import\s+"SettingsSchema\.js"\s+as\s+Schema/.test(storeSrc),
       "SettingsStore.qml imports SettingsSchema.js as Schema");

    const backupFileBlock = extractBraceBlock(storeSrc, /FileView\s*\{\s*id:\s*backupFile/);
    ok(Boolean(backupFileBlock), "SettingsStore.qml declares backupFile FileView");
    if (backupFileBlock) {
        ok(/blockWrites:\s*true/.test(backupFileBlock), "backupFile enforces blockWrites: true");
        ok(/onSaved:/.test(backupFileBlock) && /onSaveFailed:/.test(backupFileBlock),
           "backupFile tracks onSaved and onSaveFailed");
    }

    const backupFnBlock = extractBraceBlock(storeSrc, /function\s+_backup\s*\([^)]*\)\s*\{/);
    ok(Boolean(backupFnBlock), "SettingsStore.qml defines _backup()");
    if (backupFnBlock) {
        const iSet = backupFnBlock.indexOf("backupFile.setText(");
        const iWait = backupFnBlock.indexOf("backupFile.waitForJob()");
        const iCheck = backupFnBlock.indexOf('store._backupState !== "ok"');
        const iFailRet = backupFnBlock.indexOf("return false;");
        const iOkRet = backupFnBlock.indexOf("return true;");
        ok(iSet >= 0 && iWait > iSet && iCheck > iWait,
           "_backup() calls setText(), blocks via waitForJob(), and verifies _backupState === 'ok'");
        ok(iFailRet > iCheck && iOkRet > iFailRet,
           "_backup() returns false on failure before ever returning true");
    }

    const onLoadedBlock = extractBraceBlock(storeSrc, /onLoaded:\s*\{/);
    ok(Boolean(onLoadedBlock), "SettingsStore.qml defines FileView.onLoaded");
    if (onLoadedBlock) {
        const iMigrate = onLoadedBlock.indexOf("Schema.migrate(parsed)");
        const iGate = onLoadedBlock.indexOf("if (mig.needed && !store.readOnly)");
        const iBackupCall = onLoadedBlock.indexOf('if (store._backup(raw, "bak-" + mig.from))');
        const iWriteCall = onLoadedBlock.indexOf("store._write();");
        const iElseFail = onLoadedBlock.indexOf('store.status = "Settings file not migrated');
        ok(iMigrate >= 0 && iGate > iMigrate && iBackupCall > iGate && iWriteCall > iBackupCall && iElseFail > iWriteCall,
           "onLoaded runs Schema.migrate -> !readOnly gate -> synchronous _backup('bak-' + mig.from) -> _write(), with failure else-branch");
        const elseBranch = extractBraceBlock(onLoadedBlock.slice(iBackupCall), /\}\s*else\s*\{/);
        ok(Boolean(elseBranch) && elseBranch.includes("Settings file not migrated") && !elseBranch.includes("store._write()"),
           "backup failure branch in onLoaded sets failure status and never calls store._write()");
    }

    ok(/if\s*\(\s*store\.doc\s*&&\s*store\.doc\[Schema\.VERSION_KEY\]\s*===\s*undefined\s*\)/.test(storeSrc),
       "_writeNow() stamps Schema.CURRENT only when schema_version is absent (preserves newer schemas)");

    const resetFnBlock = extractBraceBlock(storeSrc, /function\s+resetAll\s*\(\)\s*\{/);
    ok(Boolean(resetFnBlock) && /_backup\([^,]+,\s*"bak-reset-"\s*\+/.test(resetFnBlock),
       "resetAll() backs up to bak-reset-<stamp> before clearing settings");

    // Hermetic temp-dir simulation of SettingsStore load/backup/migrate and rollback
    function simulateStoreLoad(settingsPath, opts) {
        const readOnly = Boolean(opts && opts.readOnly);
        const raw = fs.readFileSync(settingsPath, "utf8");
        let parsed;
        try {
            parsed = JSON.parse(raw);
            if (parsed === null || typeof parsed !== "object" || Array.isArray(parsed))
                throw new Error("top level is not an object");
        } catch (err) {
            return { ok: false, parseError: String(err), migrated: false };
        }
        const mig = ctx.migrate(parsed);
        if (mig.needed && !readOnly) {
            const bakPath = settingsPath + ".bak-" + mig.from;
            try {
                fs.writeFileSync(bakPath, raw, "utf8");
            } catch (err) {
                return {
                    ok: true,
                    migrated: false,
                    backupFailed: true,
                    error: String(err),
                    from: mig.from,
                    to: mig.to,
                    doc: parsed
                };
            }
            fs.writeFileSync(settingsPath, JSON.stringify(mig.doc, null, 2) + "\n", "utf8");
            return {
                ok: true,
                migrated: true,
                backupPath: bakPath,
                from: mig.from,
                to: mig.to,
                doc: mig.doc
            };
        }
        return { ok: true, migrated: false, needed: mig.needed, from: mig.from, to: mig.to, doc: parsed };
    }

    function rollbackFromBackup(settingsPath, fromVersion) {
        const bakPath = settingsPath + ".bak-" + fromVersion;
        if (!fs.existsSync(bakPath))
            throw new Error("missing backup: " + bakPath);
        const st = fs.statSync(bakPath);
        if (!st.isFile() || st.size === 0)
            throw new Error("unusable backup: " + bakPath);
        fs.copyFileSync(bakPath, settingsPath);
        return bakPath;
    }

    const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), "nyxus-settings-mig-"));
    try {
        ok(tmpRoot.startsWith(os.tmpdir()), "temp dir created strictly under os.tmpdir()");
        ok(!tmpRoot.includes(".config/nyxus"), "temp dir never touches ~/.config/nyxus");

        // Case A: backup -> migrate -> idempotent reload -> byte-for-byte rollback ("way back")
        const caseA = path.join(tmpRoot, "case-a");
        fs.mkdirSync(caseA);
        const settingsA = path.join(caseA, "settings.json");
        // Deliberately 4-space formatted with custom key order so byte-for-byte rollback is unmistakable
        const preMigText = [
            "{",
            '    "gtk_font": "Inter 11",',
            '    "swirl_layer": "rose",',
            '    "ui_font_scale": 1.25,',
            '    "softpress_gain": -0.5,',
            '    "hover_give_depth": 0',
            "}",
            ""
        ].join("\n");
        fs.writeFileSync(settingsA, preMigText, "utf8");
        const preBytes = fs.readFileSync(settingsA);

        const resA = simulateStoreLoad(settingsA);
        eq([resA.ok, resA.migrated, resA.from, resA.to], [true, true, 1, 5], "case A: v1 -> v5 migrated on disk");

        const bakPathA = settingsA + ".bak-1";
        ok(fs.existsSync(bakPathA), "case A: settings.json.bak-1 created");
        eq(Buffer.compare(fs.readFileSync(bakPathA), preBytes), 0,
           "case A: settings.json.bak-1 matches pre-migration document byte-for-byte");

        const migratedDisk = JSON.parse(fs.readFileSync(settingsA, "utf8"));
        eq(migratedDisk, {
            schema_version: 5,
            gtk_font: "Inter 11",
            font_scale: 1.25,
            hover_give_depth: 0
        }, "case A: settings.json on disk upgraded cleanly to v5");

        const reloadA = simulateStoreLoad(settingsA);
        eq([reloadA.ok, reloadA.migrated, reloadA.needed], [true, false, false],
           "case A: reload after migration is idempotent (no rewrite)");
        eq(Buffer.compare(fs.readFileSync(bakPathA), preBytes), 0,
           "case A: backup remains untouched after idempotent reload");

        const restoredFrom = rollbackFromBackup(settingsA, 1);
        eq(restoredFrom, bakPathA, "case A: rollback used settings.json.bak-1");
        eq(Buffer.compare(fs.readFileSync(settingsA), preBytes), 0,
           "case A: rollback restores pre-migration settings.json byte-for-byte");
        const restoredParsed = JSON.parse(fs.readFileSync(settingsA, "utf8"));
        eq(ctx.versionOf(restoredParsed), 1, "case A: restored file reads as v1 again");
        eq(restoredParsed.ui_font_scale, 1.25, "case A: restored file keeps pre-migration ui_font_scale");

        // Case B: backup failure aborts migration (EISDIR on settings.json.bak-1)
        const caseB = path.join(tmpRoot, "case-b");
        fs.mkdirSync(caseB);
        const settingsB = path.join(caseB, "settings.json");
        fs.writeFileSync(settingsB, preMigText, "utf8");
        fs.mkdirSync(settingsB + ".bak-1"); // blocks backup write portably (EISDIR) regardless of uid
        const resB = simulateStoreLoad(settingsB);
        eq([resB.ok, resB.migrated, resB.backupFailed], [true, false, true],
           "case B: backup failure reports backupFailed and refuses migration");
        eq(Buffer.compare(fs.readFileSync(settingsB), preBytes), 0,
           "case B: settings.json on disk untouched byte-for-byte when backup fails");
        eq(ctx.coerce("softpress_gain", resB.doc.softpress_gain), 1.1,
           "case B: read-time coerce() still protects runtime even when file migration aborted");

        // Case C: readOnly (NYXUS_SHELL_ROLE=lock) writes neither backup nor migrated settings.json
        const caseC = path.join(tmpRoot, "case-c");
        fs.mkdirSync(caseC);
        const settingsC = path.join(caseC, "settings.json");
        fs.writeFileSync(settingsC, preMigText, "utf8");
        const resC = simulateStoreLoad(settingsC, { readOnly: true });
        eq([resC.ok, resC.migrated], [true, false], "case C: readOnly instance never migrates");
        ok(!fs.existsSync(settingsC + ".bak-1"), "case C: readOnly instance creates no backup");
        eq(Buffer.compare(fs.readFileSync(settingsC), preBytes), 0,
           "case C: readOnly instance leaves settings.json untouched byte-for-byte");

        // Case D: future schema_version > CURRENT on disk is left completely untouched
        const caseD = path.join(tmpRoot, "case-d");
        fs.mkdirSync(caseD);
        const settingsD = path.join(caseD, "settings.json");
        const futureBytes = Buffer.from('{\n  "schema_version": 6,\n  "swirl_layer": "custom",\n  "future_flag": true\n}\n', "utf8");
        fs.writeFileSync(settingsD, futureBytes);
        const resD = simulateStoreLoad(settingsD);
        eq([resD.ok, resD.migrated, resD.needed, resD.from, resD.to], [true, false, false, 6, 6],
           "case D: future schema on disk reports needed=false");
        ok(!fs.existsSync(settingsD + ".bak-6"), "case D: future schema creates no backup");
        eq(Buffer.compare(fs.readFileSync(settingsD), futureBytes), 0,
           "case D: future schema settings.json untouched byte-for-byte");

        // Case E: corrupt / non-object JSON is never overwritten or backed up
        const caseE = path.join(tmpRoot, "case-e");
        fs.mkdirSync(caseE);
        for (const [name, content] of [["array", "[1, 2, 3]\n"], ["syntax", "{ bad json"]]) {
            const p = path.join(caseE, `${name}.json`);
            const rawBuf = Buffer.from(content, "utf8");
            fs.writeFileSync(p, rawBuf);
            const r = simulateStoreLoad(p);
            eq([r.ok, r.migrated], [false, false], `case E (${name}): refuses invalid JSON`);
            ok(!fs.existsSync(p + ".bak-1"), `case E (${name}): creates no backup`);
            eq(Buffer.compare(fs.readFileSync(p), rawBuf), 0, `case E (${name}): preserves original bytes`);
        }
    } finally {
        fs.rmSync(tmpRoot, { recursive: true, force: true });
    }
}

if (fails) {
    console.error(`settings-migration: ${fails} failure(s), ${passes} passed`);
    process.exit(1);
}
console.log(`settings-migration: all passed (${passes} assertions)`);
