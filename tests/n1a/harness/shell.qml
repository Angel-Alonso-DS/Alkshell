//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import Quickshell.Io
import "core"

// TEST ONLY. Copied over shell.qml in a throwaway copy of shell/ by tests/n1a/run.sh.
// It mirrors the real shell.qml startup and adds a `harness` IPC target that drives
// ShellState, which has no IPC of its own until profile.set lands. Never installed.
ShellRoot {
    Ipc {}

    IpcHandler {
        target: "harness"

        function setKey(key: string, json: string): string {
            return JSON.stringify(ShellState.set(key, JSON.parse(json)));
        }

        function flush(): string {
            ShellState.flush();
            return "ok";
        }

        function stats(): string {
            return JSON.stringify({
                writes: ShellState.writes,
                dirty: ShellState.dirty,
                data: ShellState.data
            });
        }

        // Changes launcher.history (the delayed key) `count` times, 5 ms apart, forcing a
        // write every `flushEvery` changes (0 = never, only the delayed write).
        function burst(count: int, flushEvery: int): string {
            burstTimer.n = 0;
            burstTimer.count = count;
            burstTimer.flushEvery = flushEvery;
            burstTimer.start();
            return "started";
        }
    }

    Timer {
        id: burstTimer

        property int n: 0
        property int count: 0
        property int flushEvery: 0

        interval: 5
        repeat: true
        onTriggered: {
            n++;
            ShellState.set("launcher.history", { app: n });
            if (flushEvery > 0 && n % flushEvery === 0)
                ShellState.flush();
            if (n >= count)
                stop();
        }
    }

    Component.onCompleted: {
        Log.info("shell", "starting");
        Config.load();
        ShellState.init();
        Log.info("shell", "started (harness)");
    }
}
