import QtQuick
import Quickshell
import Quickshell.Io

// IPC target `power` (FR-POL, FR-CORE-10). Named queries and one action with a closed set of
// values; no function takes a command or code (FR-SEC-07). Responses are JSON strings.
Scope {
    id: root

    function error(message: string): string {
        return JSON.stringify({
            ok: false,
            error: message
        });
    }

    // Why the power state cannot be read or changed, or "" when it can.
    function unavailable(): string {
        if (!PowerProfiles.available)
            return "power-profiles-daemon is not available";
        if (!PowerProfiles.ready)
            return "the power state is not confirmed yet";
        return "";
    }

    IpcHandler {
        target: "power"

        // The policies that can be chosen now and the active one.
        function list(): string {
            const why = root.unavailable();
            if (why !== "")
                return root.error(why);
            return JSON.stringify({
                ok: true,
                policies: PowerProfiles.policies,
                active: PowerProfiles.policy
            });
        }

        function get(): string {
            const why = root.unavailable();
            if (why !== "")
                return root.error(why);
            return JSON.stringify({
                ok: true,
                policy: PowerProfiles.policy
            });
        }

        // Asks the service for `policy`. `policy` in the answer is the one active at this moment:
        // the change arrives later, by the service's own event.
        function set(policy: string): string {
            const result = PowerProfiles.set(policy);
            if (!result.ok)
                return root.error(result.error);
            return JSON.stringify({
                ok: true,
                requested: policy,
                policy: PowerProfiles.policy
            });
        }
    }
}
