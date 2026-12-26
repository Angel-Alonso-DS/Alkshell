import QtQuick
import Quickshell
import "../theme"
import "Format.js" as Format

// Date (FR-BAR-02): " <icon> dd-MM", from a minute-precision clock (no polling).
Item {
    id: root

    readonly property string defaultTone: "b"
    readonly property string hoverStyle: "text"
    readonly property string defaultAction: "popout"
    // Set by the bar: colour that reads on this block's tone.
    property color textColor: Theme.foreground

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
        color: root.textColor
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: Theme.fontBold
    }
}
Item {
