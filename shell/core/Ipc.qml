import QtQuick
import Quickshell
import Quickshell.Io

// IPC target `shell` (FR-CORE-10, FR-CONF-07). Only named, read-only queries: no function
// takes a command or code (FR-SEC-07). Responses are JSON strings.
Scope {
    IpcHandler {
        target: "shell"

        // Loaded modules (always empty until Modules exists in N1b), effective
        // configuration and active profile.
        function status(): string {
            return JSON.stringify({
                ok: true,
                modules: [],
                profile: Config.profile,
                config: Config.effective
            });
        }

        // Errors and warnings found while loading the configuration.
        function errors(): string {
            return JSON.stringify({
                ok: true,
                errors: Config.issues
            });
        }
    }
}
