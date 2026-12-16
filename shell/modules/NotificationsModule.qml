import QtQuick
import "../services"
import "Format.js" as Format

// SwayNC: a bell (struck through with "do not disturb") and the count. A click opens the panel
// (`modules.notifications.action`), a right click toggles "do not disturb".
ButtonGlyph {
    readonly property string defaultTone: "none"
    readonly property string hoverStyle: "text"
    readonly property bool available: SwayNc.ready

    function secondary(): void {
        SwayNc.toggleDnd();
    }

    glyph: Format.notifications(SwayNc.count, SwayNc.dnd)
}
