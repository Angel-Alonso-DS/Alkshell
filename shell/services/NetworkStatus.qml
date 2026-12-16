pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Networking
import "../core"

// The state of the network, from NetworkManager's events.
Singleton {
    id: root

    readonly property bool available: Networking.backend === NetworkBackendType.NetworkManager
    readonly property var _devices: Networking.devices.values
    readonly property bool _wired: root._devices.some(d => d.type === DeviceType.Wired && d.connected)
    readonly property var _wifi: root._devices.find(d => d.type === DeviceType.Wifi && d.connected) || null
    readonly property var _network: root._wifi ? root._wifi.networks.values.find(n => n.connected) || null : null
    // "ethernet", "wifi", "disabled" (Wi-Fi switched off) or "disconnected".
    readonly property string state: root._wired ? "ethernet" : root._wifi ? "wifi" : !Networking.wifiEnabled ? "disabled" : "disconnected"
    // Name of the connected Wi-Fi network; empty without one.
    readonly property string essid: root._network ? root._network.name : ""
    // Wi-Fi signal, 0 to 100.
    readonly property int signalStrength: root._network ? Math.round(root._network.signalStrength * 100) : 0

    property bool _timedOut: false
    property bool _started: false

    // Called once, by shell.qml.
    function init(): void {
        Capabilities.register("network", () => ({
                    available: root.available
                }), () => root.available || root._timedOut);
        root._started = true;
    }

    Timer {
        interval: 3000
        running: root._started && !root.available
        onTriggered: root._timedOut = true
    }
}
