import QtQuick
import "../services"
import "../theme"
import "Format.js" as Format

// Title of the focused window, or "Desktop" (FR-BAR-04). Normal weight, 12 px at each side.
Item {
    id: root

    readonly property string defaultTone: "none"
    property color textColor: Theme.foreground

    // Elastic (Block.qml): the text is elided to the room the bar has for it.
    readonly property real fullWidth: label.implicitWidth + 24
    property real widthLimit: Infinity

    implicitWidth: Math.min(root.fullWidth, root.widthLimit)

    Text {
        id: label

        anchors.centerIn: parent
        width: root.implicitWidth - 24
        elide: Text.ElideRight
        text: Format.windowTitle(ActiveWindow.title)
        textFormat: Text.PlainText
        color: root.textColor
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: false
    }
}
