//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import Quickshell.Io
import "core"
import "services"
import "launcher/Search.js" as Search

// TEST ONLY. Copied over shell.qml by tests/l0/run.sh: reaches the launcher's search without its UI.
ShellRoot {
    id: harness

    property bool used: false
    readonly property var index: harness.used ? Search.prepare(Applications.entries) : []

    Ipc {}

    IpcHandler {
        target: "harness"

        // Entries known so far; the first call makes Quickshell read them.
        function count(): int {
            harness.used = true;
            return harness.index.length;
        }

        function search(query: string): string {
            harness.used = true;
            return JSON.stringify({ length: Array.from(Search.clamp(query)).length, names: Search.search(harness.index, query).map(e => e.name) });
        }
    }

    Component.onCompleted: {
        Log.info("shell", "starting");
        Config.load();
        ShellState.init();
    }
}
