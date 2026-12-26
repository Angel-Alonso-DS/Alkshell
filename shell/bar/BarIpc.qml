import QtQuick
import Quickshell
import Quickshell.Io

// IPC target `bar` (FR-BAR-06): open, close or toggle the bar of a monitor ("" = the active one).
Scope {
    IpcHandler {
        target: "bar"

        function toggle(monitor: string): string {
            return JSON.stringify(BarVisibility.set(monitor, null));
        }

        function open(monitor: string): string {
            return JSON.stringify(BarVisibility.set(monitor, true));
        }

        function close(monitor: string): string {
            return JSON.stringify(BarVisibility.set(monitor, false));
        }
    }
}
