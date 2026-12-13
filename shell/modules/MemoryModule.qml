import QtQuick
import "../services"
import "Format.js" as Format

// Memory use: "<icon> NN%". Hidden until the first reading.
Readout {
    readonly property string defaultTone: "b"
    readonly property bool available: Memory.available

    look: Format.memory(Memory.percent)

    Component.onCompleted: Memory.acquire()
    Component.onDestruction: Memory.release()
}
