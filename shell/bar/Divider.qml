import QtQuick
import "../theme"

// One divider of a group: a glyph in one tone over another (or over nothing). Empty: no width.
Rectangle {
    id: root

    property string glyph: ""
    property alias foreground: label.color

    width: root.glyph === "" ? 0 : label.implicitWidth

    Text {
        id: label

        anchors.verticalCenter: parent.verticalCenter
        text: root.glyph
        textFormat: Text.PlainText
        font.family: Theme.fontFamily
        font.pixelSize: Theme.dividerSize
        font.bold: Theme.fontBold
    }
}
