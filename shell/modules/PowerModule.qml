import QtQuick
import "../theme"

// Power (FR-BAR-02, FR-MENU-13): the NixOS logo (U+E843, as custom/distro in waybar.nix). Its popout lists the
// power policies. Needs the "power" capability (registry.js): the bar does not load it without
// power-profiles-daemon.
Item {
    id: root

    readonly property string defaultTone: "accent"
    readonly property string defaultAction: "popout"
    // Set by the bar: colour that reads on this block's tone.
    property color textColor: Theme.foreground

    implicitWidth: label.implicitWidth + 12

    Text {
        id: label

        anchors.centerIn: parent
        text: "\uE843"
        textFormat: Text.PlainText
        color: root.textColor
        font.family: Theme.fontFamily
        font.pixelSize: Theme.logoSize
        font.bold: Theme.fontBold
    }
}
