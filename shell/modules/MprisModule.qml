import QtQuick
import "../services"
import "../theme"
import "Format.js" as Format

// The media being played: "<icon> title - artist" (FR-BAR-04). Normal weight, 12 px at each side.
// Hidden without a player. A click pauses or resumes it (unless `modules.mpris.action` is set).
Item {
    id: root

    readonly property string defaultTone: "none"
    readonly property string hoverStyle: "text"
    readonly property bool available: Media.available
    property color textColor: Theme.foreground

    function primary(): void {
        Media.togglePlaying();
    }

    // Elastic (Block.qml): the text is elided to the room the bar has for it.
    readonly property real fullWidth: label.implicitWidth + 24
    property real widthLimit: Infinity

    implicitWidth: Math.min(root.fullWidth, root.widthLimit)

    Text {
        id: label

        anchors.centerIn: parent
        width: root.implicitWidth - 24
        elide: Text.ElideRight
        text: Format.media(Media.title, Media.artist, Media.paused)
        textFormat: Text.PlainText
        color: root.textColor
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: false
    }
}
