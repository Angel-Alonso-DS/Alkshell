import QtQuick
import "Format.js" as Format

// Application menu button; `menu.activate` over IPC does the same as a click.
ButtonGlyph {
    readonly property string defaultTone: "a"

    glyph: Format.GLYPH.menu
}
