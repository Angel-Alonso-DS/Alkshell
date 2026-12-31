import QtQuick
import Quickshell
import Quickshell.Io
import "../services"

// The launcher from outside (FR-LAUN-01): IPC target `launcher` and the global shortcut. `mode` is
// always given, "" means the default one; only applications exist so far. No function takes a
// command or code (FR-SEC-07).
Scope {
    id: root

    readonly property var modes: ["", "apps"]

    function run(mode: string, action: var): string {
        if (root.modes.indexOf(mode) < 0)
            return JSON.stringify({ ok: false, error: "unknown launcher mode \"" + mode + "\"" });
        return JSON.stringify(action());
    }

    // On the active monitor; closes it wherever it is open.
    function toggle(): var {
        return PopoutController.toggle("launcher", "", null);
    }

    Shortcuts {
        onLauncherPressed: root.toggle()
    }

    IpcHandler {
        target: "launcher"

        function toggle(mode: string): string {
            return root.run(mode, () => root.toggle());
        }

        function open(mode: string): string {
            return root.run(mode, () => PopoutController.openId === "launcher" ? { ok: true, id: "launcher", monitor: PopoutController.openMonitor } : PopoutController.open("launcher", "", null));
        }

        // Another popout stays open.
        function close(): string {
            return JSON.stringify(PopoutController.openId === "launcher" ? PopoutController.close("ipc") : { ok: true, closed: false, id: "", monitor: "" });
        }
    }
}
