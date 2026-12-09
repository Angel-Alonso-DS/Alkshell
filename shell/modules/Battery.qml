import QtQuick
import Quickshell.Services.UPower
import "../theme"
import "Format.js" as Format

// Battery (FR-BAR-02): "<icon> NN%". Nothing is shown until UPower reports `ready`, and the
// block is hidden when there is no battery (desktop).
Item {
    id: root

    readonly property string defaultTone: "c"
    readonly property var device: UPower.displayDevice
    readonly property bool available: root.device !== null && root.device.ready && root.device.isPresent
    readonly property var look: Format.battery(root.device ? root.device.percentage : 0, root.device !== null && root.device.state === UPowerDeviceState.Charging)

    implicitWidth: label.implicitWidth + 12

    Text {
        id: label

        anchors.centerIn: parent
        text: root.look.text
        textFormat: Text.PlainText
        color: {
            switch (root.look.tone) {
            case "charging":
                return Theme.charging;
            case "critical":
                return Theme.critical;
            case "warning":
                return Theme.warning;
            default:
                return Theme.foreground;
            }
        }
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: Theme.fontBold
    }
}
