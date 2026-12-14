import QtQuick
import "../theme"
import "Format.js" as Format

// Power menu button: accent glyph at 18 px (style.css). Its key is bound in Hyprland, so no IPC.
ButtonGlyph {
    id: root

    readonly property string defaultTone: "none"
    readonly property string hoverStyle: "background"

    glyph: Format.GLYPH.powermenu
    glyphColor: Qt.colorEqual(root.textColor, Theme.foreground) ? Theme.accent : root.textColor
    glyphSize: Math.round(Theme.fontSize * 18 / 16)
}
