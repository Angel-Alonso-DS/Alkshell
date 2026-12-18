import QtQuick
import "../core"

// Turns wheel angle into whole notches (120 each).
QtObject {
    id: root

    property real angle: 0

    // 1 up, -1 down, once per notch.
    signal step(int direction)

    function turn(delta: real): void {
        root.angle += delta;
        Log.debug("wheel", "delta " + delta + ", angle " + root.angle);
        while (root.angle >= 120) {
            root.angle -= 120;
            root.step(1);
        }
        while (root.angle <= -120) {
            root.angle += 120;
            root.step(-1);
        }
    }
}
