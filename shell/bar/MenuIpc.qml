import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

// IPC target `menu` (FR-BAR-09): what a click on the `menu` module does, for a key bind. It runs
// the configured action only; no function takes a command or code (FR-SEC-07).
Scope {
    IpcHandler {
        target: "menu"

        function activate(): string {
            const module = Config.effective.modules.menu;
            const action = module ? module.action : undefined;
            if (!action || action.type !== "exec")
                return JSON.stringify({ ok: false, error: "modules.menu.action is not configured" });
            Modules.runAction("menu", action);
            return JSON.stringify({ ok: true });
        }
    }
}
