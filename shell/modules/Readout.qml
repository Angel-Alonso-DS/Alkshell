import QtQuick
import "../theme"

// The text of an indicator module: `look` is { text, tone }, tone "normal", "warning" or "critical".
Item {
    id: root

    property var look: ({ text: "", tone: "normal" })
    // Colour that reads on the block's tone, for the normal level.
    property color textColor: Theme.foreground

    implicitWidth: label.implicitWidth + 12

    Text {
        id: label

        anchors.centerIn: parent
        text: root.look.text
        textFormat: Text.PlainText
        color: root.look.tone === "critical" ? Theme.critical : root.look.tone === "warning" ? Theme.warning : root.textColor
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: Theme.fontBold
    }
}
