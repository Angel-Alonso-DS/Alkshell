pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower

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
}
