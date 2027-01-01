.pragma library

// Declarative schema v1 of config.json and state.json, and the only validator
// (FR-CONF-01, 06, 09; FR-CORE-02). Pure functions: no I/O, no QML types.
//
// Node kinds:
//   int / number  { min, max }
//   bool
//   string        { enum, minLength, pattern }
//   list          { items, minItems }    (replaced as a unit, never merged)
//   object        { props, additional, check }  (props: fixed keys; additional: schema of any other key;
//                 check(cleaned): a problem text when keys that are valid one by one do not go together)
// Common fields: default, nullable, noDefault (object without effective default),
// layers (which files may carry the key; an object accepts any layer one of its keys accepts;
// without it a node is config.json only).
//
// The defaults, ranges and enum values below are provisional where the approved schema
// (CLAUDE.md, etapa 4) only names the key.

const SUPPORTED_VERSION = 1;

// Must match theme/profiles/*.json once Theme exists (N2).
const PROFILES = ["minimal", "balanced", "expressive"];
const POLICIES = ["power-saver", "normal", "performance"];

// Keys every `modules.<id>` accepts.
const MODULE_KEYS = {
    // `exec` runs argv through Exec; `popout` opens the module's popout.
    action: {
        type: "object",
        props: {
            type: { type: "string", enum: ["popout", "exec"] },
            argv: { type: "list", items: { type: "string", minLength: 1 }, minItems: 1 }
        },
        check: action => {
            if (action.type === undefined)
                return "type is required";
            if (action.type === "exec" && action.argv === undefined)
                return "type exec requires a non-empty argv";
            // `env` runs it (Exec.runAction) and would read "name=value" as an assignment.
            if (action.argv !== undefined && action.argv.length > 0 && String(action.argv[0]).indexOf("=") >= 0)
                return "argv[0] must not contain \"=\"";
            return null;
        }
    },
    // No default here: each module declares its own tone.
    tone: { type: "string", enum: ["a", "b", "c", "accent", "none"] }
};

const monitor = {
    type: "object",
    props: {
        visibility: { type: "string", enum: ["always", "auto", "onDemand"], default: "always" },
        hideDelay: { type: "int", min: 0, max: 60000, default: 1000 },
        height: { type: "int", min: 16, max: 200, default: 42 },
        modules: {
            type: "object",
            props: {
                left: { type: "list", items: { type: "string", minLength: 1 }, default: ["menu", "workspaces", "window"] },
                center: { type: "list", items: { type: "string", minLength: 1 }, default: ["cputemp", "memory", "cpu", "fade-out", "power", "fade-in", "time", "date", "network", "bluetooth"] },
                right: { type: "list", items: { type: "string", minLength: 1 }, default: ["mpris", "audio", "backlight", "battery", "fade-out", "notifications", "powermenu"] }
            }
        }
    }
};

// Same keys as monitors.default, without defaults: connector entries are merged over it.
function withoutDefaults(node) {
    const copy = { type: node.type };
    for (const k of ["min", "max", "enum", "minLength", "items"]) {
        if (k in node)
            copy[k] = node[k];
    }
    if (node.props) {
        copy.props = {};
        for (const k in node.props)
            copy.props[k] = withoutDefaults(node.props[k]);
    }
    return copy;
}

const SCHEMA = {
    type: "object",
    props: {
        version: { type: "int", min: 1, default: SUPPORTED_VERSION },
        profile: { type: "string", enum: PROFILES, default: "balanced", layers: ["config", "state"] },
        overrides: {
            type: "object",
            default: {},
            props: {
                animations: {
                    type: "object",
                    props: {
                        enabled: { type: "bool" },
                        intensity: { type: "number", min: 0, max: 1 },
                        durationScale: { type: "number", min: 0, max: 4 }
                    }
                },
                transparency: { type: "number", min: 0, max: 1 },
                shadows: { type: "object", props: { enabled: { type: "bool" } } }
            }
        },
        power: {
            type: "object",
            props: { initial: { type: "string", enum: POLICIES, nullable: true, default: null } }
        },
        exec: {
            type: "object",
            props: { terminal: { type: "list", items: { type: "string", minLength: 1 }, minItems: 1, default: ["kitty"] } }
        },
        monitors: {
            type: "object",
            props: { default: monitor },
            additional: withoutDefaults(monitor)
        },
        modules: {
            type: "object",
            default: {},
            props: {
                cputemp: {
                    type: "object",
                    props: Object.assign({
                        // hwmon chip name and temperature label; unset: the adapter's known sensors.
                        sensor: {
                            type: "object",
                            props: {
                                chip: { type: "string", minLength: 1 },
                                label: { type: "string", minLength: 1 }
                            },
                            check: sensor => (sensor.chip === undefined) !== (sensor.label === undefined) ? "chip and label go together" : null
                        }
                    }, MODULE_KEYS)
                },
                network: {
                    type: "object",
                    // On Wi-Fi, show the network name after the icon (absent: false).
                    props: Object.assign({ essid: { type: "bool" } }, MODULE_KEYS)
                }
            },
            additional: { type: "object", props: MODULE_KEYS }
        },
        popouts: {
            type: "object",
            default: {},
            additional: {
                type: "object",
                props: {
                    width: { type: "int", min: 100, max: 4000 },
                    animation: { type: "bool" }
                }
            }
        },
        launcher: {
            type: "object",
            props: {
                // The grid of applications, in px (FR-LAUN-09).
                grid: {
                    type: "object",
                    props: {
                        columns: { type: "int", min: 1, max: 12, default: 5 },
                        rows: { type: "int", min: 1, max: 12, default: 3 },
                        cellWidth: { type: "int", min: 48, max: 400, default: 104 },
                        cellHeight: { type: "int", min: 48, max: 400, default: 100 },
                        iconSize: { type: "int", min: 16, max: 256, default: 44 }
                    }
                },
                // Desktop entries the launcher does not show, by id: the file name without ".desktop".
                hidden: { type: "list", items: { type: "string", minLength: 1 }, default: [] },
                modes: { type: "list", items: { type: "string", minLength: 1 }, default: [] },
                keys: { type: "object", default: {}, additional: { type: "string", minLength: 1 } },
                history: { type: "object", default: {}, layers: ["state"], additional: { type: "int", min: 0 } }
            }
        },
        theme: {
            type: "object",
            props: {
                font: {
                    type: "object",
                    props: {
                        family: { type: "string", minLength: 1, default: "JetBrainsMono Nerd Font" },
                        size: { type: "int", min: 8, max: 48, default: 16 }
                    }
                },
                colors: {
                    type: "object",
                    default: {},
                    additional: { type: "string", pattern: "^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$" }
                }
            }
        }
    }
};

const FILES = { config: "config.json", state: "state.json" };

// ---------------------------------------------------------------- helpers

function isObject(v) {
    return v !== null && typeof v === "object" && !Array.isArray(v);
}

function clone(v) {
    return v === undefined ? undefined : JSON.parse(JSON.stringify(v));
}

function show(v) {
    const s = JSON.stringify(v);
    return s === undefined ? "undefined" : (s.length > 80 ? s.slice(0, 77) + "..." : s);
}

function getPath(obj, path) {
    let cur = obj;
    for (const k of path) {
        if (!isObject(cur) || !(k in cur))
            return undefined;
        cur = cur[k];
    }
    return cur;
}

// Deep for objects, replacement for everything else (lists included).
function merge(base, over) {
    if (!isObject(base) || !isObject(over))
        return clone(over);
    const out = clone(base);
    for (const k in over)
        out[k] = k in out ? merge(out[k], over[k]) : clone(over[k]);
    return out;
}

function defaultOf(node) {
    if ("default" in node)
        return clone(node.default);
    if (node.type !== "object")
        return undefined;
    const out = {};
    for (const k in node.props || {}) {
        const d = defaultOf(node.props[k]);
        if (d !== undefined)
            out[k] = d;
    }
    return out;
}

function defaults() {
    return defaultOf(SCHEMA);
}

function layerAllowed(node, layer) {
    if (node.layers)
        return node.layers.indexOf(layer) >= 0;
    if (node.type === "object" && node.props) {
        for (const k in node.props) {
            if (layerAllowed(node.props[k], layer))
                return true;
        }
        return false;
    }
    return layer === "config";
}

function nodeAt(path) {
    let node = SCHEMA;
    for (const k of path) {
        if (node.type !== "object")
            return null;
        node = (node.props && node.props[k]) || node.additional || null;
        if (!node)
            return null;
    }
    return node;
}

// Dotted paths of the keys state.json may hold (the closed list of FR-CONF-03).
function stateKeys() {
    const out = [];
    const walk = (node, path) => {
        for (const k in node.props || {}) {
            const child = node.props[k];
            if (child.layers && child.layers.indexOf("state") >= 0)
                out.push(path.concat(k).join("."));
            else if (child.type === "object" && !child.layers)
                walk(child, path.concat(k));
        }
    };
    walk(SCHEMA, []);
    return out;
}

// ------------------------------------------------------------- validation

// Returns why `value` does not fit a non-object node, or null if it does.
function scalarProblem(node, value) {
    if (value === null)
        return node.nullable ? null : "null is not allowed";
    switch (node.type) {
    case "bool":
        return typeof value === "boolean" ? null : "expected a boolean";
    case "int":
    case "number":
        if (typeof value !== "number" || !isFinite(value))
            return "expected a number";
        if (node.type === "int" && Math.floor(value) !== value)
            return "expected an integer";
        if ("min" in node && value < node.min)
            return "below the minimum " + node.min;
        if ("max" in node && value > node.max)
            return "above the maximum " + node.max;
        return null;
    case "string":
        if (typeof value !== "string")
            return "expected a string";
        if (node.enum && node.enum.indexOf(value) < 0)
            return "not one of " + node.enum.join(", ");
        if (node.minLength && value.length < node.minLength)
            return "shorter than " + node.minLength + " characters";
        if (node.pattern && !(new RegExp(node.pattern)).test(value))
            return "does not match " + node.pattern;
        return null;
    case "list":
        if (!Array.isArray(value))
            return "expected a list";
        if (node.minItems && value.length < node.minItems)
            return "fewer than " + node.minItems + " items";
        for (let i = 0; i < value.length; i++) {
            const p = scalarProblem(node.items, value[i]);
            if (p)
                return "item " + i + ": " + p;
        }
        return null;
    }
    return "unsupported schema node";
}

function report(ctx, code, path, raw, text, applied, from) {
    const dotted = path.join(".");
    const file = FILES[ctx.layer];
    ctx.issues.push({
        level: "warn",
        code: code,
        layer: ctx.layer,
        file: file,
        path: dotted,
        rejected: raw === undefined ? null : raw,
        applied: applied === undefined ? null : applied,
        appliedFrom: from,
        message: dotted + " in " + file + ": " + text
    });
}

function reject(ctx, path, raw, problem) {
    const applied = getPath(ctx.lower, path);
    const from = applied === undefined ? "" : ctx.lowerFrom(path);
    report(ctx, "invalid", path, raw,
        problem + "; rejected " + show(raw) + ", "
            + (applied === undefined ? "key dropped" : "applied " + show(applied) + " (" + from + ")"),
        applied, from);
}

// Validates `raw` against `node`, appending issues. Returns the cleaned value, or
// undefined if it was rejected (the rejection is recorded as an issue).
// ctx: { layer, issues, lower (effective config below this layer), lowerFrom(path) }
function clean(node, raw, path, ctx) {
    if (node.type !== "object" || raw === null) {
        const problem = scalarProblem(node, raw);
        if (problem === null)
            return clone(raw);
        reject(ctx, path, raw, problem);
        return undefined;
    }
    if (!isObject(raw)) {
        reject(ctx, path, raw, "expected an object");
        return undefined;
    }
    const out = {};
    for (const k in raw) {
        const fixed = node.props && node.props[k];
        const child = fixed || node.additional;
        const here = path.concat(k);
        if (!child) {
            report(ctx, "unknown", here, raw[k], "unknown key; ignored", null, "");
        } else if (fixed && !layerAllowed(fixed, ctx.layer)) {
            report(ctx, "unknown", here, raw[k], "not allowed in " + FILES[ctx.layer] + "; ignored", null, "");
        } else {
            const v = clean(child, raw[k], here, ctx);
            if (v !== undefined)
                out[k] = v;
        }
    }
    const problem = node.check ? node.check(out) : null;
    if (problem) {
        reject(ctx, path, raw, problem);
        return undefined;
    }
    return out;
}

// The one load-and-validate function (R13). `config` and `state` are the parsed JSON
// documents, or undefined when the file is absent or unusable; `fileIssues` carries the
// read/parse problems found by the caller. Returns the cleaned layers, the effective
// config and every issue.
function build(config, state, fileIssues) {
    const issues = (fileIssues || []).slice();
    const base = defaults();

    let configLayer = {};
    if (config !== undefined) {
        configLayer = clean(SCHEMA, config, [], {
            layer: "config", issues: issues, lower: base, lowerFrom: () => "defaults"
        }) || {};
        if (typeof configLayer.version === "number" && configLayer.version > SUPPORTED_VERSION) {
            report({ layer: "config", issues: issues }, "version", ["version"], configLayer.version,
                "schema version " + configLayer.version + " is newer than the supported "
                    + SUPPORTED_VERSION + "; interpreted on a best-effort basis",
                configLayer.version, "config.json");
        }
    }
    const withConfig = merge(base, configLayer);

    let stateLayer = {};
    if (state !== undefined) {
        stateLayer = clean(SCHEMA, state, [], {
            layer: "state", issues: issues, lower: withConfig,
            lowerFrom: path => getPath(configLayer, path) !== undefined ? "config.json" : "defaults"
        }) || {};
    }
    return {
        configLayer: configLayer,
        stateLayer: stateLayer,
        effective: merge(withConfig, stateLayer),
        issues: issues
    };
}

// Validates a runtime change of one state.json key (ShellState.set).
// Returns { ok: true, value } or { ok: false, error }.
function validateStateValue(dotted, value) {
    if (stateKeys().indexOf(dotted) < 0)
        return { ok: false, error: dotted + " is not a state.json key" };
    const path = dotted.split(".");
    const issues = [];
    const v = clean(nodeAt(path), value, path, {
        layer: "state", issues: issues, lower: defaults(), lowerFrom: () => "defaults"
    });
    if (v === undefined || issues.length > 0)
        return { ok: false, error: issues.length > 0 ? issues[0].message : "invalid value" };
    return { ok: true, value: v };
}
