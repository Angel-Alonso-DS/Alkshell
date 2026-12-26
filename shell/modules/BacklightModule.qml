import QtQuick
import "../services"
import "Format.js" as Format

// Screen backlight: "<icon> NN%"; the wheel changes it (FR-BAR-04). The keys are bound in
// Hyprland, so there is no IPC for this action (FR-BAR-09).
Readout {
    id: root

    readonly property string defaultTone: "b"
    readonly property bool available: Backlight.ready
    // One step per whole notch of `delta`; also called by the tests.
    function wheel(delta: real): void {
        steps.turn(delta);
    }

    WheelSteps {
        id: steps

        onStep: direction => Backlight.step(direction)
    }

    look: Format.backlight(Backlight.percent)

    // Set by the bar: nothing is polled for a hidden bar (FR-BAR-08).
    property bool barVisible: true

    PollUser {
        service: Backlight
        active: root.barVisible
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => root.wheel(event.angleDelta.y)
    }
}
