import QtQuick
import "../services"
import "Format.js" as Format

// CPU usage: "<icon> NN%". Hidden until two samples are in.
Readout {
    id: root

    readonly property string defaultTone: "c"
    readonly property bool available: Cpu.available

    look: Format.cpu(Cpu.percent)

    // Set by the bar: nothing is polled for a hidden bar (FR-BAR-08).
    property bool barVisible: true

    PollUser {
        service: Cpu
        active: root.barVisible
    }
}
