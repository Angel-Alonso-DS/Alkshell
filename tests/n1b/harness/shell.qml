//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import Quickshell.Io
import "core"
import "core/Version.js" as Version

// TEST ONLY. Copied over shell.qml in a throwaway copy of shell/ by tests/n1b/run.sh, together
// with test modules and a test registry. It mirrors the real startup and adds a `harness` IPC
// target: Exec is not exposed by the real shell (FR-SEC-07), so tests reach it only here.
// Asynchronous Exec results are stored by id and read back with `result`.
ShellRoot {
    id: harness

    property var results: ({})
    property int lastId: 0

    function store(): int {
        const id = ++harness.lastId;
        harness.results[id] = null;
        return id;
    }

    Ipc {}

    // Stands in for the bars: one Loader per enabled module, not inside a window, reporting to
    // Modules as the bars do.
    Instantiator {
        model: Modules.enabled

        delegate: Loader {
            id: loader

            required property string modelData

            source: Modules.sourceFor(loader.modelData)
            onLoaded: Modules.reportLoaded(loader.modelData)
            onStatusChanged: {
                if (loader.status === Loader.Error)
                    Modules.reportFailed(loader.modelData, Qt.createComponent(loader.source).errorString());
            }
        }
    }

    IpcHandler {
        target: "harness"

        function setKey(key: string, json: string): string {
            return JSON.stringify(ShellState.set(key, JSON.parse(json)));
        }

        // Exec.run(argv, callback, owner); returns an id for `result`. Arguments are JSON
        // objects ({"argv": [...]}): the Quickshell CLI splits a leading `[a,b]` into several arguments.
        function run(argv: string, owner: string): int {
            const id = harness.store();
            Exec.run(JSON.parse(argv).argv, r => harness.results[id] = r, owner === "" ? undefined : owner);
            return id;
        }

        function hypr(args: string): int {
            const id = harness.store();
            Exec.hyprDispatch(JSON.parse(args).args, r => harness.results[id] = r);
            return id;
        }

        function launch(entryId: string): string {
            const entry = DesktopEntries.byId(entryId);
            if (!entry)
                return "no such entry";
            Exec.launchEntry(entry);
            return "ok";
        }

        // Whether a Quickshell `major`.`minor` is outside the supported range.
        function versionOutside(major: int, minor: int): bool {
            return Version.outside((a, b) => major > a || (major === a && minor >= b));
        }

        function result(id: int): string {
            const r = harness.results[id];
            return r ? JSON.stringify(r) : "pending";
        }
    }

    Component.onCompleted: {
        Log.info("shell", "starting");
        Config.load();
        ShellState.init();
        Modules.start();
        Monitors.init();
        Log.info("shell", "started (harness)");
    }

    Component.onDestruction: ShellState.persist()
}
