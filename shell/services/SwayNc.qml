pragma Singleton

import QtQuick
import Quickshell
import "../core"
import "NotificationState.js" as State

// SwayNC's notification count and "do not disturb", from `swaync-client -swb`. The subscription
// answers even without a daemon, so the daemon is asked for first.
Singleton {
    id: root

    property bool available: false
    property bool settled: false
    // The values below have been received.
    property bool ready: false
    property int count: 0
    property bool dnd: false

    property int _attempts: 0

    // Called once, by shell.qml.
    function init(): void {
        Capabilities.register("notifications", () => ({
                    available: root.available
                }), () => root.settled);
        root._ask();
    }

    function toggleDnd(): void {
        Exec.run(["swaync-client", "-d", "-sw"], null, "adapter:notifications");
    }

    // Fails at once (exit 1) while SwayNC is not on the bus. It may still be starting with the
    // session, so it is asked a few times.
    function _ask(): void {
        root._attempts += 1;
        Exec.run(["swaync-client", "-D", "-sw"], result => {
            if (result.started && result.exitCode === 0) {
                root.available = true;
                root.settled = true;
                root._subscribe();
            } else if (!result.started || root._attempts >= 5) {
                Log.warn("adapter:notifications", "SwayNC does not answer; the notifications module stays off until the shell restarts");
                root.settled = true;
            } else {
                retry.restart();
            }
        });
    }

    function _subscribe(): void {
        Exec.subscribe(["swaync-client", "-swb"], line => {
            const state = State.parse(line);
            if (state === null) {
                Log.warn("adapter:notifications", "unexpected line from swaync-client: " + line);
                return;
            }
            Log.debug("adapter:notifications", "event " + line);
            root.count = state.count;
            root.dnd = state.dnd;
            root.ready = true;
        }, () => {
            root.ready = false;
            Log.warn("adapter:notifications", "the swaync-client subscription ended; starting it again in 5 s");
            resubscribe.restart();
        });
    }

    Timer {
        id: retry

        interval: 2000
        onTriggered: root._ask()
    }

    Timer {
        id: resubscribe

        interval: 5000
        onTriggered: root._subscribe()
    }
}
