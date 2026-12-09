pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "ConfigSchema.js" as Schema

// Named ShellState because `State` collides with the QtQuick.State type.
// Runtime state persisted in state.json (FR-CONF-03, 13). The only file the shell writes.
// Only the closed list of keys in the schema (Schema.stateKeys()) is accepted. Writes are
// atomic (FileView.atomicWrites, default true) and delayed; a failed write is logged and the
// shell keeps running, retrying when the state changes again (FR-PROF-06).
Singleton {
    id: root

    readonly property int writeDelay: 500

    // In-memory state: only keys that were set, nested like the file.
    property var data: ({})
    // A change is waiting for a successful write.
    property bool dirty: false
    // Successful writes since startup.
    property int writes: 0

    // Takes the state.json content Config validated at startup. A corrupt file is replaced.
    function init(): void {
        root.data = JSON.parse(JSON.stringify(Config.stateLayer));
        if (Config.stateCorrupt) {
            Log.warn("state", "state.json was not usable at startup; it will be rewritten");
            root.schedule();
        }
    }

    // Changes one state key. Returns { ok: true } or { ok: false, error }; a rejected
    // value changes nothing.
    function set(key: string, value: var): var {
        const checked = Schema.validateStateValue(key, value);
        if (!checked.ok) {
            Log.error("state", "change rejected: " + checked.error);
            return checked;
        }
        const path = key.split(".");
        let node = root.data;
        for (let i = 0; i < path.length - 1; i++) {
            if (typeof node[path[i]] !== "object")
                node[path[i]] = {};
            node = node[path[i]];
        }
        node[path[path.length - 1]] = checked.value;
        Config.applyState(root.data);
        root.schedule();
        return { ok: true };
    }

    function schedule(): void {
        root.dirty = true;
        delay.restart();
    }

    function flush(): void {
        delay.stop();
        file.setText(JSON.stringify(root.data, null, 2) + "\n");
    }

    Timer {
        id: delay

        interval: root.writeDelay
        onTriggered: root.flush()
    }

    FileView {
        id: file

        path: Config.statePath
        atomicWrites: true
        printErrors: false
        onSaved: {
            root.writes++;
            // A change made while this write was in flight has its own timer running.
            root.dirty = delay.running;
        }
        onSaveFailed: error => {
            root.dirty = true;
            Log.warn("state", "could not write state.json (error " + error
                + "); the change stays in memory and is retried on the next change");
        }
    }
}
