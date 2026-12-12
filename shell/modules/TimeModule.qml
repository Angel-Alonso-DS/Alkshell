import QtQuick
import Quickshell
import "../theme"
import "Format.js" as Format

// Time (FR-BAR-02): "<icon> HH:mm", from a minute-precision clock (no polling).
Item {
    id: root

    readonly property string defaultTone: "c"
    // FR-BAR-11: the time in 12 h.
    readonly property string tooltipText: Format.time12Text(clock.date)
    // Set by the bar: colour that reads on this block's tone.
    property color textColor: Theme.foreground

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
        color: root.textColor
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: Theme.fontBold
    }
}
