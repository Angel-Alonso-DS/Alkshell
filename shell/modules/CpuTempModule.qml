import QtQuick
import "../services"
import "Format.js" as Format

// CPU temperature: "<icon> NN.N°C". Hidden until the first reading, and without a sensor.
Readout {
    id: root

    readonly property string defaultTone: "a"
    readonly property bool available: CpuTemp.available

    look: Format.cpuTemperature(CpuTemp.celsius)

    // Set by the bar: nothing is polled for a hidden bar (FR-BAR-08).
    property bool barVisible: true

    PollUser {
        service: CpuTemp
        active: root.barVisible
    }
}
