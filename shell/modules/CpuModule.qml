import QtQuick
import "../services"
import "Format.js" as Format

// CPU usage: "<icon> NN%". Hidden until two samples are in.
Readout {
    readonly property string defaultTone: "c"
    readonly property bool available: Cpu.available

    look: Format.cpu(Cpu.percent)

    Component.onCompleted: Cpu.acquire()
    Component.onDestruction: Cpu.release()
}
