pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import "../core"

// The default Bluetooth adapter, from BlueZ's events. A machine without one is not a problem
// (FR-MENU-11): the module is hidden.
Singleton {
    id: root

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool available: root.adapter !== null
    // "off", "connected" or "on" (powered, with no device connected).
    readonly property string state: !root.available || !root.adapter.enabled ? "off" : root.adapter.devices.values.some(d => d.connected) ? "connected" : "on"

    property bool _timedOut: false
    property bool _started: false

    // Called once, by shell.qml.
    function init(): void {
        Capabilities.register("bluetooth", () => ({
                    available: root.available,
                    adapter: root.available ? root.adapter.adapterId : ""
                }), () => root.available || root._timedOut, true);
        root._started = true;
    }

    Timer {
        interval: 3000
        running: root._started && !root.available
        onTriggered: root._timedOut = true
    }
}
