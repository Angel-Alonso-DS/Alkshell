import QtQuick
import Quickshell
import Quickshell.Io

// IPC target `bar` (FR-BAR-06): show, hide or toggle the bar of a monitor ("" = the active one).
// From the command line `show` needs `--` (`ipc call -- bar show ""`): Quickshell 0.3.0 reads a
// bare `show` as its own `ipc show` subcommand.
Scope {
    IpcHandler {
        target: "bar"

        function toggle(monitor: string): string {
            return JSON.stringify(BarVisibility.set(monitor, null));
        }

        function show(monitor: string): string {
            return JSON.stringify(BarVisibility.set(monitor, true));
        }

        function hide(monitor: string): string {
            return JSON.stringify(BarVisibility.set(monitor, false));
        }
    }
}
