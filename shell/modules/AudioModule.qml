import QtQuick
import "../services"
import "Format.js" as Format

// Volume of the default sink: "<icon> NN%" (FR-BAR-10). A click toggles mute, the wheel moves it
// 5 %. Those keys are bound in Hyprland, so there is no IPC (FR-BAR-09).
Readout {
    id: root

    readonly property string defaultTone: "a"
    readonly property string hoverStyle: "text"
    readonly property bool available: Audio.available
    // FR-BAR-11: the current output.
    readonly property string tooltipText: Format.audioTooltip(Audio.sinkName)

    // One step per whole notch of `delta`; also called by the tests.
    function wheel(delta: real): void {
        steps.turn(delta);
    }

    look: ({ text: Format.audio(Audio.percent, Audio.muted), tone: "normal" })

    WheelSteps {
        id: steps

        onStep: direction => Audio.step(direction)
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => root.wheel(event.angleDelta.y)
    }
}
