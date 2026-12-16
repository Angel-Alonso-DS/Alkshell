import QtQuick
import "../services"
import "Format.js" as Format

// Network state: an icon (FR-BAR-04). Its action has no default.
ButtonGlyph {
    readonly property string defaultTone: "a"
    readonly property string hoverStyle: "text"

    padding: 10
    glyph: Format.network(NetworkStatus.state, NetworkStatus.signalStrength)
}
