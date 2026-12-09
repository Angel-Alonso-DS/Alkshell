pragma Singleton

import QtQuick
import Quickshell

// In-memory log plus journal output (FR-CORE-09, NFR-OBS-01). Every entry carries a
// timestamp, a level, the module that wrote it and a message. The journal line starts
// with `[module]`; Qt adds its own level prefix.
Singleton {
    id: root

    readonly property int capacity: 500

    // Oldest first, at most `capacity` entries: { time, level, module, message }.
    property var entries: []

    function debug(module: string, message: string): void {
        root.write("debug", module, message);
    }

    function info(module: string, message: string): void {
        root.write("info", module, message);
    }

    function warn(module: string, message: string): void {
        root.write("warn", module, message);
    }

    function error(module: string, message: string): void {
        root.write("error", module, message);
    }

    // Entries of level warn or error, oldest first.
    function problems(): var {
        return root.entries.filter(e => e.level === "warn" || e.level === "error");
    }

    function write(level: string, module: string, message: string): void {
        root.entries.push({
            time: new Date().toISOString(),
            level: level,
            module: module,
            message: message
        });
        if (root.entries.length > root.capacity)
            root.entries.splice(0, root.entries.length - root.capacity);

        const line = "[" + module + "] " + message;
        switch (level) {
        case "debug":
            console.debug(line);
            break;
        case "warn":
            console.warn(line);
            break;
        case "error":
            console.error(line);
            break;
        default:
            console.info(line);
        }
    }
}
