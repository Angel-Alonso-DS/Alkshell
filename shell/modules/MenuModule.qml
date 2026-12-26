import QtQuick
import "Format.js" as Format

// Application menu button; `menu.activate` over IPC does the same as a click.
ButtonGlyph {
    readonly property string defaultTone: "none"
    readonly property string hoverStyle: "text"

    glyph: Format.GLYPH.menu
}
