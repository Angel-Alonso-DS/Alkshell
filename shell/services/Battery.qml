pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import "../core"

// Display battery, normalized (NFR-MNT-02: the modules never touch UPower). UPower gives
// provisional values until `ready`, so nothing should be shown before then.
Singleton {
    id: root

    readonly property var device: UPower.displayDevice

    // UPower answered (the values are final).
    readonly property bool ready: root.device !== null && root.device.ready
    // There is a battery (false on a desktop).
    readonly property bool present: root.ready && root.device.isPresent
    // The module may show: UPower is ready and there is a battery.
    readonly property bool available: root.present
    // Charge, 0 to 1.
    readonly property real percentage: root.present ? root.device.percentage : 0
    readonly property bool charging: root.present && root.device.state === UPowerDeviceState.Charging
    // "charging", "discharging", "full", "empty" or "idle" (not charging, or unknown); "" without a battery.
    readonly property string state: {
        if (!root.present)
            return "";
        switch (root.device.state) {
        case UPowerDeviceState.Charging:
            return "charging";
        case UPowerDeviceState.Discharging:
            return "discharging";
        case UPowerDeviceState.FullyCharged:
            return "full";
        case UPowerDeviceState.Empty:
            return "empty";
        }
        return "idle";
    }
    // Seconds until full (charging) or empty (discharging); 0 when UPower has no estimate.
    readonly property real secondsLeft: root.state === "charging" ? root.device.timeToFull : root.state === "discharging" ? root.device.timeToEmpty : 0

    // Missing hardware hides the module and is logged at info level.
    function _report(): void {
        if (root.ready && !root.present)
            Log.info("adapter:battery", "no battery on this machine");
    }

    // Deferred: when `ready` changes, the `present` binding has not been re-evaluated yet and still
    // says false on a machine with a battery.
    onReadyChanged: Qt.callLater(root._report)
    Component.onCompleted: Qt.callLater(root._report)
}
