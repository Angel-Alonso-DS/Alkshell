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
    // Keys written at once instead of after the delay (FR-PROF-02); the delay is for
    // launcher.history, which changes often.
    readonly property var immediateKeys: ["profile"]

    // In-memory state: only keys that were set, nested like the file.
    property var data: ({})
    // A change is waiting for a successful write.
    property bool dirty: false
    // Successful writes since startup.
    property int writes: 0

    // Content the file is known to hold (null when unknown). FileView.setText emits neither
    // `saved` nor `saveFailed` when the text is identical to the file's, so equal text is
    // skipped here instead of waiting for a signal that never comes.
    property var _known: null

    // Takes the state.json content Config validated at startup. A corrupt file is replaced.
    function init(): void {
        root._known = file.text();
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
        if (root.immediateKeys.indexOf(key) >= 0) {
            root.dirty = true;
            root.flush();
        } else {
            root.schedule();
        }
        return { ok: true };
    }

    function schedule(): void {
        root.dirty = true;
        delay.restart();
    }

    function flush(): void {
        delay.stop();
        const text = JSON.stringify(root.data, null, 2) + "\n";
        if (text === root._known) {
            root.dirty = false;
            return;
        }
        root._known = text;
        file.setText(text);
    }

    // Writes a pending change synchronously. shell.qml calls it when the root is destroyed,
    // which happens on orderly exits (`quickshell kill`, reload). Quickshell exits without
    // destroying singletons, and SIGTERM runs no QML at all (it only catches SIGABRT and
    // SIGSEGV), so a delayed change can still be lost when the unit stops.
    function persist(): void {
        if (!root.dirty)
            return;
        file.blockWrites = true;
        root.flush();
    }

    Timer {
        id: delay

        interval: root.writeDelay
        onTriggered: root.flush()
    }

    FileView {
        id: file

        path: Config.statePath
        blockLoading: true
        atomicWrites: true
        printErrors: false
        onSaved: {
            root.writes++;
            // A change made while this write was in flight has its own timer running.
            root.dirty = delay.running;
        }
        onSaveFailed: error => {
            root._known = null;
            root.dirty = true;
            Log.warn("state", "could not write state.json (error " + error
                + "); the change stays in memory and is retried on the next change");
        }
    }
}
