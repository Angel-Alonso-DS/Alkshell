import QtQuick
import "../services"
import "Format.js" as Format

// CPU temperature: "<icon> NN.N°C". Hidden until the first reading, and without a sensor.
Readout {
    readonly property string defaultTone: "a"
    readonly property bool available: CpuTemp.available

    look: Format.cpuTemperature(CpuTemp.celsius)

    Component.onCompleted: CpuTemp.acquire()
    Component.onDestruction: CpuTemp.release()
}
