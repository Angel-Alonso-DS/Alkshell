import QtQuick
import Quickshell
import "../theme"
import "Format.js" as Format

// Date (FR-BAR-02): " <icon> dd-MM", from a minute-precision clock (no polling).
Item {
    id: root

    readonly property string defaultTone: "b"

    implicitWidth: label.implicitWidth + 6

    SystemClock {
        id: clock

        precision: SystemClock.Minutes
    }

    Text {
        id: label

        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: Format.dateText(clock.date)
        textFormat: Text.PlainText
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: Theme.fontBold
    }
}
