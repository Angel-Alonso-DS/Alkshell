import QtQuick
import "../theme"

// A button module: one glyph. A click runs `modules.<id>.action`, or the module's `defaultAction`, and
// without either it does nothing.
Item {
    id: root

    required property string glyph
    property color textColor: Theme.foreground
    property color glyphColor: root.textColor
    property int glyphSize: Theme.fontSize

    // Both sides together; `offset` shifts the glyph when the two sides are not equal.
    property int padding: 24
    property int offset: 0

    implicitWidth: label.implicitWidth + root.padding

    Text {
        id: label

        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.offset
        text: root.glyph
        textFormat: Text.PlainText
        color: root.glyphColor
        font.family: Theme.fontFamily
        font.pixelSize: root.glyphSize
        font.bold: Theme.fontBold
    }
}
