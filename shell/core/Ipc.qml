import QtQuick
import Quickshell
import Quickshell.Io
import "ConfigSchema.js" as Schema

// IPC target `shell` (FR-CORE-10, FR-CONF-07). Only named, read-only queries: no function
// takes a command or code (FR-SEC-07). Responses are JSON strings.
Scope {
    id: root

    // The open popout, as `{ id, monitor, grab: { requested, active } }` or null; set by shell.qml
    // (core cannot depend on the popouts).
    property var popout: null

    IpcHandler {
        target: "shell"

        // Loaded and failed modules, effective configuration, active profile, the current monitor
        // assignment (connector -> settings), the bars and the open popout (null when none).
        function status(): string {
            return JSON.stringify({
                ok: true,
                modules: Modules.loaded.slice().sort(),
                failedModules: Modules.failed,
                profile: Config.profile,
                config: Config.effective,
                monitors: Monitors.assignment,
                bars: Monitors.barGeometry(),
                popout: root.popout
            });
        }

        // FR-CAP-01 (power only for now): what the system offers, as the adapters report it.
        // Reading it changes nothing.
        function capabilities(): string {
            return JSON.stringify({
                ok: true,
                capabilities: Capabilities.collect()
            });
        }

        // Configuration and module problems, and the warnings and errors of the in-memory log.
        function errors(): string {
            return JSON.stringify({
                ok: true,
                errors: Problems.list,
                log: Log.problems()
            });
        }
    }

    // FR-PROF-02, 06 and FR-CORE-07.
    IpcHandler {
        target: "profile"

        function list(): string {
            return JSON.stringify({
                ok: true,
                profiles: Schema.PROFILES,
                active: Config.profile
            });
        }

        function get(): string {
            return JSON.stringify({
                ok: true,
                profile: Config.profile
            });
        }

        // An unknown id changes nothing and answers with the profile still active.
        function set(id: string): string {
            const result = ShellState.set("profile", id);
            if (!result.ok) {
                return JSON.stringify({
                    ok: false,
                    error: result.error,
                    profile: Config.profile
                });
            }
            return JSON.stringify({
                ok: true,
                profile: Config.profile
            });
        }
    }
}
