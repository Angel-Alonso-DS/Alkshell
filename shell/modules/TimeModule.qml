import QtQuick
import Quickshell
import "../theme"
import "Format.js" as Format

// Time (FR-BAR-02): "<icon> HH:mm", from a minute-precision clock (no polling).
Item {
    id: root

    readonly property string defaultTone: "c"

    implicitWidth: label.implicitWidth + 6

    SystemClock {
        id: clock

        precision: SystemClock.Minutes
    }

    Text {
        id: label

        anchors.verticalCenter: parent.verticalCenter
        text: Format.timeText(clock.date)
        textFormat: Text.PlainText
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: Theme.fontBold
    }
}
