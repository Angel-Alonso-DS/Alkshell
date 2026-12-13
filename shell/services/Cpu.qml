pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "SensorParse.js" as Parse

// CPU usage from /proc/stat, every 10 s while a module uses it (FR-BAR-04, FR-BAR-08). Usage is a
// difference of two samples, so the second one of a run comes 1 s after the first.
Singleton {
    id: root

    readonly property int interval: 10000
    property int users: 0
    readonly property bool active: root.users > 0 && !Polling.paused

    property bool available: false
    property int percent: 0
    property var _previous: null

    function acquire(): void {
        root.users += 1;
    }

    function release(): void {
        root.users -= 1;
    }

    onActiveChanged: {
        if (!root.active) {
            second.stop();
            root._previous = null;
        }
    }

    function _sample(text: string): void {
        const current = Parse.stat(text);
        if (current === null) {
            Log.warn("adapter:cpu", "cannot parse " + file.path);
            return;
        }
        if (root._previous === null) {
            second.restart();
        } else {
            const value = Parse.usage(root._previous, current);
            if (value !== null) {
                root.percent = value;
                root.available = true;
            }
        }
        root._previous = current;
    }

    function _poll(): void {
        Log.debug("poll", "cpu");
        file.reload();
    }

    Timer {
        interval: root.interval
        running: root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: root._poll()
    }

    Timer {
        id: second

        interval: 1000
        onTriggered: root._poll()
    }

    FileView {
        id: file

        path: root.users > 0 ? Paths.proc + "/stat" : ""
        printErrors: false
        onLoaded: root._sample(file.text())
        onLoadFailed: Log.warn("adapter:cpu", "cannot read " + file.path)
    }
}
