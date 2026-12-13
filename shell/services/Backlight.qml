pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel
import "../core"
import "SensorParse.js" as Parse

// Screen backlight from /sys/class/backlight (the first device by name); changes go through
// brightnessctl (FR-BAR-04). A write by another program is picked up by the file watch; the 5 s
// poll covers the changes the kernel does not announce (FR-BAR-08).
Singleton {
    id: root

    readonly property int interval: 5000
    property int users: 0

    property string device: ""
    property bool settled: false
    readonly property bool available: root.device !== ""
    // The values below are read.
    property bool ready: false
    property int maximum: 0
    property int value: 0
    readonly property int percent: root.maximum > 0 ? Math.round(100 * root.value / root.maximum) : 0

    property bool _detecting: false
    // name -> max_brightness, for the entries that have one.
    property var _maxima: ({})
    property int _pending: -1

    // Called once, by shell.qml.
    function init(): void {
        Capabilities.register("backlight", () => ({
                    available: root.available,
                    device: root.device
                }), () => root.settled, true);
        root._detecting = true;
    }

    function acquire(): void {
        root.users += 1;
    }

    function release(): void {
        root.users -= 1;
    }

    // direction > 0 raises the brightness one step, < 0 lowers it.
    function step(direction: int): void {
        if (!root.available || direction === 0)
            return;
        Exec.run(["brightnessctl", "-e4", "-n2", "set", direction > 0 ? "5%+" : "5%-"], () => root._reload(), "adapter:backlight");
    }

    function _reload(): void {
        if (file.path.toString() !== "")
            file.reload();
    }

    function _entry(name: string, maximum: var): void {
        if (maximum !== null && maximum > 0)
            root._maxima[name] = maximum;
        root._pending -= 1;
        if (root._pending === 0)
            root._settle();
    }

    function _settle(): void {
        if (root.settled)
            return;
        const names = Object.keys(root._maxima).sort();
        if (names.length > 0) {
            root.maximum = root._maxima[names[0]];
            root.device = names[0];
            Log.info("adapter:backlight", "device " + names[0]);
        }
        root.settled = true;
    }

    // A FolderListModel over a missing folder lists the working directory instead: an entry only
    // counts when its max_brightness can be read under the requested folder.
    Loader {
        active: root._detecting

        sourceComponent: Item {
            FolderListModel {
                id: folders

                folder: "file://" + Paths.sys + "/class/backlight"
                showDirs: true
                showFiles: true
                onStatusChanged: {
                    if (folders.status !== FolderListModel.Ready || root.settled)
                        return;
                    const names = [];
                    for (let i = 0; i < folders.count; i++)
                        names.push(folders.get(i, "fileName"));
                    root._pending = names.length;
                    entries.model = names;
                    if (names.length === 0)
                        root._settle();
                }
            }

            Instantiator {
                id: entries

                model: []

                delegate: FileView {
                    id: maxFile

                    required property string modelData

                    path: Paths.sys + "/class/backlight/" + maxFile.modelData + "/max_brightness"
                    printErrors: false
                    onLoaded: root._entry(maxFile.modelData, Parse.integer(maxFile.text()))
                    onLoadFailed: root._entry(maxFile.modelData, null)
                }
            }
        }
    }

    // No backlight class at all (and a FolderListModel that never reports): give up after 2 s.
    Timer {
        interval: 2000
        running: root._detecting && !root.settled
        onTriggered: root._settle()
    }

    Timer {
        interval: root.interval
        running: root.users > 0 && root.available && !Polling.paused
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            Log.debug("poll", "backlight");
            file.reload();
        }
    }

    FileView {
        id: file

        path: root.users > 0 && root.available ? Paths.sys + "/class/backlight/" + root.device + "/brightness" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: file.reload()
        onLoaded: {
            const value = Parse.integer(file.text());
            if (value === null)
                return;
            root.value = value;
            root.ready = true;
        }
        onLoadFailed: Log.warn("adapter:backlight", "cannot read " + file.path)
    }
}
