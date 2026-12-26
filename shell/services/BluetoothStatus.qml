pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import "../core"

// The default Bluetooth adapter, from BlueZ's events. A machine without one is not a problem
// (FR-MENU-11): the module is hidden. Quickshell logs a warning when it cannot create its BlueZ
// object manager, which is what happens with no `bluetoothd` on the system bus (no hardware), so
// `Bluetooth` is not touched until `org.bluez` has an owner.
Singleton {
    id: root

    readonly property var adapter: root._owned ? Bluetooth.defaultAdapter : null
    readonly property bool available: root.adapter !== null
    // "off", "connected" or "on" (powered, with no device connected).
    readonly property string state: !root.available || !root.adapter.enabled ? "off" : root.adapter.devices.values.some(d => d.connected) ? "connected" : "on"

    // Names of the connected devices (empty when the adapter is off or none is connected).
    readonly property var connectedNames: !root.available || !root.adapter.enabled ? [] : root.adapter.devices.values.filter(d => d.connected).map(d => d.name)

    property bool _timedOut: false
    property bool _started: false
    // Whether the bus has been asked, and whether `org.bluez` has an owner.
    property bool _checked: false
    property bool _owned: false

    // Called once, by shell.qml.
    function init(): void {
        Capabilities.register("bluetooth", () => ({
                    available: root.available,
                    adapter: root.available ? root.adapter.adapterId : ""
                }), () => root._checked && (!root._owned || root.available || root._timedOut), true);
        Exec.run(["busctl", "--system", "--json=short", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner", "s", "org.bluez"], result => {
            let owned = false;
            if (result.started && result.exitCode === 0) {
                try {
                    owned = JSON.parse(result.stdout).data[0] === true;
                } catch (e) {
                    owned = false;
                }
            }
            root._owned = owned;
            root._checked = true;
        });
        root._started = true;
    }

    Timer {
        interval: 3000
        running: root._started && root._owned && !root.available
        onTriggered: root._timedOut = true
    }
}
