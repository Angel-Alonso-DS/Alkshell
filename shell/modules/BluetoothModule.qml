import QtQuick
import "../services"
import "Format.js" as Format

// Bluetooth state: an icon (FR-BAR-04). Its action has no default.
ButtonGlyph {
    readonly property string defaultTone: "a"
    readonly property string hoverStyle: "text"

    // FR-BAR-11: the connected devices, or the state.
    readonly property string tooltipText: BluetoothStatus.available ? Format.bluetoothTooltip(BluetoothStatus.state, BluetoothStatus.connectedNames) : ""

    padding: 10
    glyph: Format.bluetooth(BluetoothStatus.state)
}
