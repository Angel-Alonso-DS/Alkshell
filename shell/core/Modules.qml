pragma Singleton

import QtQuick
import QtQml.Models
import Quickshell
import "../modules/registry.js" as Registry

// Module loader (FR-CORE-05, 06, 09). A module is enabled when its id appears in any
// `monitors.*.modules` list (default included); only enabled modules are created, each in
// its own Loader, so one failing to load does not affect the others (S8).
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

    property bool _active: false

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
        root._active = true;
        Log.info("modules", "enabled: " + JSON.stringify(enabled));
    }

    function reportLoaded(id: string): void {
        root.loaded = root.loaded.concat([id]);
        Log.info("module:" + id, "loaded");
    }

    function reportFailed(id: string, error: string): void {
        root.failed = root.failed.concat([{ id: id, error: error.trim() }]);
        Log.error("module:" + id, "failed to load: " + error.trim());
    }

    Instantiator {
        model: root._active ? root.enabled : []

        delegate: Loader {
            id: loader

            required property string modelData

            source: Quickshell.shellPath("modules/" + Registry.MODULES[loader.modelData])
            onLoaded: root.reportLoaded(loader.modelData)
            onStatusChanged: {
                if (loader.status === Loader.Error) {
                    // Loader does not expose the reason; a Component created from the same source does.
                    root.reportFailed(loader.modelData, Qt.createComponent(loader.source).errorString());
                }
            }
        }
    }
}
