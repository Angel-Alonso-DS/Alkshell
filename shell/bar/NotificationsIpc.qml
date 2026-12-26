import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "../services"

// IPC target `notifications` (FR-BAR-09): `toggle` is the click on the module and `toggleDnd` the
// right click.
Scope {
    id: root

    function answer(run: var): string {
        if (!SwayNc.available)
            return JSON.stringify({ ok: false, error: "SwayNC is not available" });
        run();
        return JSON.stringify({ ok: true });
    }

    IpcHandler {
        target: "notifications"

        function toggle(): string {
            return root.answer(() => Modules.runAction("notifications", Modules.actionFor("notifications", "")));
        }

        function toggleDnd(): string {
            return root.answer(() => SwayNc.toggleDnd());
        }
    }
}
