pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "SensorParse.js" as Parse

// Memory use from /proc/meminfo, every 10 s while a module uses it (FR-BAR-04, FR-BAR-08).
Singleton {
    id: root

    readonly property int interval: 10000
    property int users: 0

    property bool available: false
    property int percent: 0
    // Used (MemTotal - MemAvailable) and total memory, in kB; 0 before the first reading.
    property real usedKb: 0
    property real totalKb: 0

    function acquire(): void {
        root.users += 1;
    }

    function release(): void {
        root.users -= 1;
    }

    Timer {
        interval: root.interval
        running: root.users > 0
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            Log.debug("poll", "memory");
            file.reload();
        }
    }

    FileView {
        id: file

        path: root.users > 0 ? Paths.proc + "/meminfo" : ""
        printErrors: false
        onLoaded: {
            const value = Parse.memory(file.text());
            if (value === null) {
                Log.warn("adapter:memory", "cannot parse " + file.path);
                return;
            }
            const kb = Parse.memoryKb(file.text());
            root.percent = value;
            root.usedKb = kb.usedKb;
            root.totalKb = kb.totalKb;
            root.available = true;
        }
        onLoadFailed: Log.warn("adapter:memory", "cannot read " + file.path)
    }
}
