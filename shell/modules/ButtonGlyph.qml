import QtQuick
import "../theme"

// A button module: one glyph. It has no default action: a click runs `modules.<id>.action`, and
// without one it does nothing.
Item {
    id: root

    required property string glyph
    property color textColor: Theme.foreground
    property color glyphColor: root.textColor
    property int glyphSize: Theme.fontSize

    property int padding: 24

    implicitWidth: label.implicitWidth + root.padding

    Text {
        id: label

        anchors.centerIn: parent
        text: root.glyph
        textFormat: Text.PlainText
        color: root.glyphColor
        font.family: Theme.fontFamily
        font.pixelSize: root.glyphSize
        font.bold: Theme.fontBold
    }
}
