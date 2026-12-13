pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "SensorParse.js" as Parse

// CPU temperature from hwmon, every 5 s while a module uses it (FR-BAR-04, FR-BAR-08). The sensor
// is found by chip name and label, because the hwmonN numbers change between boots:
// `modules.cputemp.sensor` {chip, label}, or else the first of `_known` that exists.
Singleton {
    id: root

    readonly property int interval: 5000
    property int users: 0

    // Found once, when the first module asks.
    property string input: ""
    property bool settled: false
    property bool available: false
    property real celsius: 0

    readonly property var _known: [
        { chip: "k10temp", label: "Tctl" },
        { chip: "coretemp", label: "Package id 0" }
    ]
    // The configured sensor, or null.
    readonly property var _configured: {
        const module = Config.effective.modules.cputemp;
        return module && module.sensor && module.sensor.chip ? module.sensor : null;
    }
    readonly property var _wanted: root._configured ? [root._configured] : root._known

    // Detection: the names of hwmon0..31, then the labels temp1..16 of the wanted chips.
    property bool _detecting: false
    property var _chips: ({})
    property int _pendingChips: 32
    property var _labels: []
    property var _found: ({})
    property int _pendingLabels: -1

    function acquire(): void {
        root.users += 1;
        root._detecting = true;
    }

    function release(): void {
        root.users -= 1;
    }

    function _chip(index: int, name: string): void {
        if (name !== "")
            root._chips[index] = name;
        root._pendingChips -= 1;
        if (root._pendingChips > 0)
            return;
        const candidates = [];
        for (const i of Object.keys(root._chips)) {
            if (!root._wanted.some(w => w.chip === root._chips[i]))
                continue;
            for (let n = 1; n <= 16; n++)
                candidates.push({ chip: root._chips[i], base: Paths.sys + "/class/hwmon/hwmon" + i + "/temp" + n });
        }
        root._pendingLabels = candidates.length;
        root._labels = candidates;
        if (candidates.length === 0)
            root._settle();
    }

    function _label(candidate: var, label: string): void {
        if (label !== "") {
            const key = candidate.chip + "/" + label;
            if (!root._found[key])
                root._found[key] = candidate.base + "_input";
        }
        root._pendingLabels -= 1;
        if (root._pendingLabels === 0)
            root._settle();
    }

    function _settle(): void {
        const match = root._wanted.find(w => root._found[w.chip + "/" + w.label]);
        if (match) {
            root.input = root._found[match.chip + "/" + match.label];
            Log.info("adapter:cputemp", "sensor " + match.chip + "/" + match.label + " at " + root.input);
        } else if (root._configured) {
            Log.warn("adapter:cputemp", "no temperature sensor " + root._configured.chip + "/" + root._configured.label + " (modules.cputemp.sensor)");
        } else {
            Log.info("adapter:cputemp", "no temperature sensor " + root._known.map(w => w.chip + "/" + w.label).join(" or ") + " on this machine; modules.cputemp.sensor selects another");
        }
        root.settled = true;
    }

    Instantiator {
        model: root._detecting ? 32 : 0

        delegate: FileView {
            id: chipFile

            required property int index

            path: Paths.sys + "/class/hwmon/hwmon" + chipFile.index + "/name"
            printErrors: false
            onLoaded: root._chip(chipFile.index, chipFile.text().trim())
            onLoadFailed: root._chip(chipFile.index, "")
        }
    }

    Instantiator {
        model: root._labels

        delegate: FileView {
            id: labelFile

            required property var modelData

            path: labelFile.modelData.base + "_label"
            printErrors: false
            onLoaded: root._label(labelFile.modelData, labelFile.text().trim())
            onLoadFailed: root._label(labelFile.modelData, "")
        }
    }

    Timer {
        interval: root.interval
        running: root.users > 0 && root.input !== "" && !Polling.paused
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            Log.debug("poll", "cputemp");
            file.reload();
        }
    }

    FileView {
        id: file

        path: root.input
        printErrors: false
        onLoaded: {
            const value = Parse.integer(file.text());
            if (value === null) {
                Log.warn("adapter:cputemp", "cannot parse " + file.path);
                return;
            }
            root.celsius = value / 1000;
            root.available = true;
        }
        onLoadFailed: Log.warn("adapter:cputemp", "cannot read " + file.path)
    }
}
