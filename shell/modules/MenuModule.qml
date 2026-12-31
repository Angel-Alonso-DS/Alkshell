import QtQuick
import "Format.js" as Format

// Application menu button: a click opens the launcher under it (FR-BAR-04), unless `modules.menu.action`
// is configured; `menu.activate` over IPC does the same with the launcher centred.
ButtonGlyph {
    readonly property string defaultAction: "popout"
    readonly property string defaultTone: "none"
    readonly property string hoverStyle: "text"

    glyph: Format.GLYPH.menu
}
