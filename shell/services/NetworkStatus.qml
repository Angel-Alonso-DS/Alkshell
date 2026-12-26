pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Networking
import "../core"
import "NetParse.js" as Parse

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

    // The connected device (wired first) and its IPv4 address as "a.b.c.d/len" ("" when unknown).
    // Quickshell 0.3.0 does not expose addresses: `ip` is asked when the device or the state changes
    // (a lease renewed to another address is not seen until then).
    readonly property var _active: root._wired ? root._devices.find(d => d.type === DeviceType.Wired && d.connected) || null : root._wifi
    readonly property string ifname: root._active ? root._active.name : ""
    property string address: ""

    property bool _timedOut: false
    property bool _started: false

    onIfnameChanged: root._lookup(true)
    onStateChanged: root._lookup(true)

    // Reads the address again, keeping the one shown until the answer (the tooltip is about to appear).
    // No polling: it is called when the device or the state changes and when the network tooltip is asked.
    function refresh(): void {
        root._lookup(false);
    }

    // `changed`: the device or the state changed, so the old address no longer applies; an answer with
    // no address is tried once more after 2 s (the lease may not be in yet).
    function _lookup(changed: bool): void {
        retry.stop();
        if (changed)
            root.address = "";
        const name = root.ifname;
        if (name === "" || (root.state !== "ethernet" && root.state !== "wifi"))
            return;
        Exec.run(["ip", "-j", "-4", "addr", "show", "dev", name], result => {
            if (name !== root.ifname)
                return;
            root.address = result.started && result.exitCode === 0 ? Parse.ipv4(result.stdout) : "";
            if (root.address === "" && changed && result.started && result.exitCode === 0)
                retry.start();
        }, "adapter:network");
    }

    function init(): void {
        Capabilities.register("network", () => ({
                    available: root.available
                }), () => root.available || root._timedOut);
        root._started = true;
    }

    Timer {
        id: retry

        interval: 2000
        onTriggered: root._lookup(false)
    }

    Timer {
        interval: 3000
        running: root._started && !root.available
        onTriggered: root._timedOut = true
    }
}
