pragma Singleton

import QtQuick
import Quickshell
import "Groups.js" as Groups
import "../modules/registry.js" as Registry
import "../popouts/registry.js" as Popouts

// Module registry (FR-CORE-05, 06, 09). A module is enabled when its id appears in any
// `monitors.*.modules` list (default included); only enabled modules are created, each by a
// Loader in the bars (so one failing to load does not affect the others, S8). Modules only
// keeps the enabled list and gathers what the Loaders report.
Singleton {
    id: root

    readonly property var zones: ["left", "center", "right"]

    // Ids that were enabled and are in the registry.
    property var enabled: []
    // Ids that loaded: [id].
    property var loaded: []
    // Ids that failed to load: [{ id, error }].
    property var failed: []
    // Ids found in a list but missing from the registry (discarded): structured warnings.
    property var unknown: []
    // Ids not loaded because the capability they need is missing: [{ id, capability, hardware }].
    property var unavailable: []
    // `popout` actions of modules without a popout (discarded): structured warnings.
    property var discarded: []

    // Warnings and errors in the same shape as Config.issues.
    readonly property var problems: root.unknown.concat(root.discarded, root.unavailable.filter(u => !u.hardware).map(u => ({
                level: "warn",
                code: "capability-missing",
                module: u.id,
                message: "module " + u.id + " not loaded: the \"" + u.capability + "\" capability is not available"
            })), root.failed.map(f => ({
                level: "error",
                code: "load-failed",
                module: f.id,
                message: "module " + f.id + " failed to load: " + f.error
            })))

    function known(id: string): bool {
        return Object.prototype.hasOwnProperty.call(Registry.MODULES, id);
    }

    // Drops ids outside the registry and the marks beside them; otherwise unchanged.
    function cleanList(ids: var): var {
        return Groups.clean(ids, id => root.known(id));
    }

    // Reads the configuration (Config must be loaded) and starts loading the enabled modules.
    function start(): void {
        const monitors = Config.effective.monitors;
        const seen = {};
        const enabled = [];
        const unknown = [];
        for (const connector of Object.keys(monitors)) {
            const lists = monitors[connector].modules;
            if (!lists)
                continue;
            for (const zone of root.zones) {
                for (const id of (lists[zone] || [])) {
                    if (Groups.isMark(id))
                        continue;
                    if (!root.known(id)) {
                        const path = "monitors." + connector + ".modules." + zone;
                        const message = path + ": unknown module \"" + id + "\"; discarded";
                        unknown.push({ level: "warn", code: "unknown-module", module: id, path: path, message: message });
                        Log.warn("modules", message);
                    } else if (!seen[id]) {
                        seen[id] = true;
                        enabled.push(id);
                    }
                }
            }
        }
        // FR-MENU-01: a popout action on a module that has no popout is discarded with a warning.
        const discarded = [];
        for (const id of enabled) {
            const action = Config.effective.modules[id] ? Config.effective.modules[id].action : undefined;
            if (action && action.type === "popout" && !root.hasPopout(id)) {
                const path = "modules." + id + ".action";
                const message = path + ": module \"" + id + "\" has no popout; action discarded";
                discarded.push({ level: "warn", code: "action-discarded", module: id, path: path, message: message });
                Log.warn("modules", message);
            }
        }
        root.unknown = unknown;
        root.discarded = discarded;
        root.enabled = enabled;
        Log.info("modules", "enabled: " + JSON.stringify(enabled));
    }

    // The popout module `id` opens ("" when none).
    function popoutOf(id: string): string {
        return Popouts.popoutOf(id);
    }

    function hasPopout(id: string): bool {
        return root.popoutOf(id) !== "";
    }

    // What a click on the module does: `{ type: "exec", argv }`, `{ type: "popout" }` or null.
    // The configured action wins unless it was discarded; otherwise the fixed `exec` default of the
    // registry, or the module's own (`defaultAction`, "popout" or ""), which needs a popout to exist.
    function actionFor(id: string, defaultAction: string): var {
        const configured = Config.effective.modules[id] ? Config.effective.modules[id].action : undefined;
        if (configured && !(configured.type === "popout" && !root.hasPopout(id)))
            return configured;
        if (Object.prototype.hasOwnProperty.call(Registry.DEFAULT_ACTIONS, id))
            return { type: "exec", argv: Registry.DEFAULT_ACTIONS[id] };
        return defaultAction === "popout" && root.hasPopout(id) ? { type: "popout" } : null;
    }

    // Runs an `exec` action (FR-MENU-01); the module only asks, Exec executes (NFR-MNT-02).
    function runAction(id: string, action: var): void {
        Log.info("module:" + id, "exec action " + JSON.stringify(action.argv));
        Exec.runAction(action.argv, "module:" + id);
    }

    // Capability a module needs ("" when it needs none), from the registry.
    function requirement(id: string): string {
        const requires = Registry.REQUIRES;
        return requires && Object.prototype.hasOwnProperty.call(requires, id) ? requires[id] : "";
    }

    // "available" when the module can load, "pending" while its adapter is still finding out,
    // "unavailable" (or "unknown": no adapter registered it) when it cannot.
    function capabilityState(id: string): string {
        const capability = root.requirement(id);
        return capability === "" ? "available" : Capabilities.state(capability);
    }

    // Source URL of a registered module. It must be a URL of the shell's own scheme (qs:@/…): a
    // module loaded from a file path (Quickshell.shellPath) gets its own instance of every singleton.
    function sourceFor(id: string): url {
        return Qt.resolvedUrl("../modules/" + Registry.MODULES[id]);
    }

    // The bars (one Loader per module and per bar) report here. Several bars report the same
    // id: results are grouped by id, so each id appears once.
    function reportLoaded(id: string): void {
        if (root.loaded.indexOf(id) >= 0)
            return;
        root.loaded = root.loaded.concat([id]);
        Log.info("module:" + id, "loaded");
    }

    // A module that needs a capability the system lacks is not loaded: one line per id, a warning
    // (also in `problems`) unless what is missing is hardware.
    function reportUnavailable(id: string): void {
        if (root.unavailable.some(u => u.id === id))
            return;
        const capability = root.requirement(id);
        const hardware = Capabilities.isHardware(capability);
        root.unavailable = root.unavailable.concat([{ id: id, capability: capability, hardware: hardware }]);
        if (hardware)
            Log.info("module:" + id, "not loaded: this machine has no " + capability);
        else
            Log.warn("module:" + id, "not loaded: the \"" + capability + "\" capability is not available");
    }

    function reportFailed(id: string, error: string): void {
        if (root.failed.some(f => f.id === id))
            return;
        root.failed = root.failed.concat([{ id: id, error: error.trim() }]);
        Log.error("module:" + id, "failed to load: " + error.trim());
    }
}
