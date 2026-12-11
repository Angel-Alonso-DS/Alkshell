import QtQuick
import Quickshell
import Quickshell.Io

// IPC target `popout` (FR-MENU-01, FR-MENU-17, FR-CORE-10). Opens and closes the popouts of the
// fixed registry; no function takes a command or code (FR-SEC-07). Quickshell IPC has no optional
// arguments, so `monitor` is always given and "" means the active monitor. It lives in popouts/
// and not in services/ because it drives the UI controller (ui -> services -> core), and it has
// no capability provider: a popout is not a service.
Scope {
    IpcHandler {
        target: "popout"

        // Opens popout `id`, or closes it when it is the one open.
        function toggle(id: string, monitor: string): string {
            return JSON.stringify(PopoutController.toggle(id, monitor, null));
        }

        // Opens popout `id`, closing any other first.
        function open(id: string, monitor: string): string {
            return JSON.stringify(PopoutController.open(id, monitor, null));
        }

        function close(): string {
            return JSON.stringify(PopoutController.close("ipc"));
        }
    }
}
