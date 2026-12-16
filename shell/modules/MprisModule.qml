import QtQuick
import "../services"
import "../theme"
import "Format.js" as Format

// The media being played: "<icon> title - artist" (FR-BAR-04). Normal weight, 12 px at each side.
// Hidden without a player.
Item {
    id: root

    readonly property string defaultTone: "none"
    readonly property string hoverStyle: "text"
    readonly property bool available: Media.available
    property color textColor: Theme.foreground

    implicitWidth: label.implicitWidth + 24

    Text {
        id: label

        anchors.centerIn: parent
        text: Format.media(Media.title, Media.artist, Media.paused)
        textFormat: Text.PlainText
        color: root.textColor
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        font.bold: false
    }
}
