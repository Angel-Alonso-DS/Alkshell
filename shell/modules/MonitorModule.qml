import QtQuick
import "Format.js" as Format

// Monitor settings button (the desktop's secondary bar). Its key is bound in Hyprland, so no IPC.
ButtonGlyph {
    readonly property string defaultTone: "none"

    glyph: Format.GLYPH.monitor
}
