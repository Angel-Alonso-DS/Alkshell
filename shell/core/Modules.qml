pragma Singleton

import QtQuick
import Quickshell
import "../modules/registry.js" as Registry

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

    // Warnings and errors in the same shape as Config.issues.
    readonly property var problems: root.unknown.concat(root.failed.map(f => ({
                level: "error",
                code: "load-failed",
                module: f.id,
                message: "module " + f.id + " failed to load: " + f.error
            })))

    function known(id: string): bool {
        return Object.prototype.hasOwnProperty.call(Registry.MODULES, id);
    }

    // Drops ids outside the registry; the list is otherwise unchanged.
    function cleanList(ids: var): var {
        return ids.filter(id => root.known(id));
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
        root.unknown = unknown;
        root.enabled = enabled;
        Log.info("modules", "enabled: " + JSON.stringify(enabled));
    }

    // Source URL of a registered module.
    function sourceFor(id: string): url {
        return Quickshell.shellPath("modules/" + Registry.MODULES[id]);
    }

    // The bars (one Loader per module and per bar) report here. Several bars report the same
    // id: results are grouped by id, so each id appears once.
    function reportLoaded(id: string): void {
        if (root.loaded.indexOf(id) >= 0)
            return;
        root.loaded = root.loaded.concat([id]);
        Log.info("module:" + id, "loaded");
    }

    function reportFailed(id: string, error: string): void {
        if (root.failed.some(f => f.id === id))
            return;
        root.failed = root.failed.concat([{ id: id, error: error.trim() }]);
        Log.error("module:" + id, "failed to load: " + error.trim());
    }
}
