import QtQuick
import "../services"
import "../theme"
import "Format.js" as Format

// Title of the focused window, or "Desktop" (FR-BAR-04). Normal weight, 12 px at each side.
Item {
    id: root

    readonly property string defaultTone: "none"
    property color textColor: Theme.foreground

    implicitWidth: label.implicitWidth + 24

    Text {
        id: label

        anchors.centerIn: parent
        text: Format.windowTitle(ActiveWindow.title)
        textFormat: Text.PlainText
        color: root.textColor
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: false
    }
}
