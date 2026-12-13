import QtQuick
import "../services"
import "Format.js" as Format

// Screen backlight: "<icon> NN%"; the wheel changes it (FR-BAR-04). The keys are bound in
// Hyprland, so there is no IPC for this action (FR-BAR-09).
Readout {
    id: root

    readonly property string defaultTone: "b"
    readonly property bool available: Backlight.ready
    // Wheel angle not yet turned into a step (120 per notch).
    property real angle: 0

    // One step per whole notch of `delta`; also called by the tests.
    function wheel(delta: real): void {
        root.angle += delta;
        while (root.angle >= 120) {
            root.angle -= 120;
            Backlight.step(1);
        }
        while (root.angle <= -120) {
            root.angle += 120;
            Backlight.step(-1);
        }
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
