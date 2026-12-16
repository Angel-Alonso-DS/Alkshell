import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

// IPC target of a button module without a key bind (`menu`, `network`, `bluetooth`; FR-BAR-09):
// `activate()` does what a click does. It runs the configured action only; no function takes a
// command or code (FR-SEC-07).
Scope {
    id: root

    required property string moduleId

    IpcHandler {
        target: root.moduleId

        function activate(): string {
            const action = Modules.actionFor(root.moduleId, "");
            if (!action || action.type !== "exec")
                return JSON.stringify({ ok: false, error: "modules." + root.moduleId + ".action is not configured" });
            Modules.runAction(root.moduleId, action);
            return JSON.stringify({ ok: true });
        }
    }
}
