import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "../popouts"

// IPC target of a button module without a key bind (`menu`, `network`, `bluetooth`; FR-BAR-09):
// `activate()` does what a click does: the configured `exec` action, or the module's popout, here with
// no button under it. No function takes a command or code (FR-SEC-07).
Scope {
    id: root

    required property string moduleId
    // What the module does without a configured action: "popout" or "".
    property string defaultAction: ""

    IpcHandler {
        target: root.moduleId

        function activate(): string {
            const action = Modules.actionFor(root.moduleId, root.defaultAction);
            if (!action)
                return JSON.stringify({ ok: false, error: "modules." + root.moduleId + ".action is not configured" });
            if (action.type === "popout")
                return JSON.stringify(PopoutController.toggle(Modules.popoutOf(root.moduleId), "", null));
            Modules.runAction(root.moduleId, action);
            return JSON.stringify({ ok: true });
        }
    }
}
