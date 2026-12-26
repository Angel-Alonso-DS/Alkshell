import QtQuick
import "../services"
import "../theme"
import "Format.js" as Format

// Battery (FR-BAR-02): "<icon> NN%", from the Battery adapter. Nothing is shown until it is
// ready, and the block is hidden when there is no battery (desktop).
Item {
    id: root

    readonly property string defaultTone: "c"
    readonly property bool available: Battery.available
    readonly property var look: Format.battery(Battery.percentage, Battery.charging)
    // FR-BAR-11: the time left, or the state when there is no estimate.
    readonly property string tooltipText: root.available ? Format.batteryTooltip(Battery.state, Battery.secondsLeft) : ""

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
