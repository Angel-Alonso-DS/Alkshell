import QtQuick
import "../services"
import "Format.js" as Format

// Bluetooth state: an icon (FR-BAR-04). Its action has no default.
ButtonGlyph {
    readonly property string defaultTone: "a"
    readonly property string hoverStyle: "text"

    padding: 10
    glyph: Format.bluetooth(BluetoothStatus.state)
}
