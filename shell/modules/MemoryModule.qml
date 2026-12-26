import QtQuick
import "../services"
import "Format.js" as Format

// Memory use: "<icon> NN%". Hidden until the first reading.
Readout {
    id: root

    readonly property string defaultTone: "b"
    readonly property bool available: Memory.available

    look: Format.memory(Memory.percent)
    // FR-BAR-11: used and total memory.
    readonly property string tooltipText: Memory.available ? Format.memoryTooltip(Memory.usedKb, Memory.totalKb) : ""

    // Set by the bar: nothing is polled for a hidden bar (FR-BAR-08).
    property bool barVisible: true

    PollUser {
        service: Memory
        active: root.barVisible
    }
}
