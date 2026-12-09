//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import Quickshell.Io
import "core"
import "services"
import "theme"

// TEST ONLY. Copied over shell.qml in a throwaway copy of shell/ by tests/n2/hyprland-local.sh.
// It runs on the offscreen platform inside the user's Hyprland session (no bar) and exposes the
// Workspaces adapter and Exec.hyprDispatch through a `harness` IPC target.
ShellRoot {
    property var results: ({})
    property int lastId: 0

    Ipc {}

    IpcHandler {
        target: "harness"

        // Workspaces.focus(id), the action a click on a workspace button asks for. `id` is JSON, so
        // that a wrong type can be sent: 7 or "7; reboot".
        function focus(id: string): string {
            return JSON.stringify(Workspaces.focus(JSON.parse(id)));
        }

        // Workspaces.ready; the first read also makes the adapter connect to Hyprland.
        function ready(): string {
            return JSON.stringify(Workspaces.ready);
        }

        // Workspaces of one monitor as the adapter lists them.
        function workspaces(monitor: string): string {
            return JSON.stringify(Workspaces.forMonitor(monitor));
        }

        // Exec.hyprDispatch(args) with the result stored by id. Arguments are a JSON object
        // ({"args": [...]}): the Quickshell CLI splits a leading `[a,b]` into several arguments.
        function hypr(args: string): int {
            const id = ++lastId;
            results[id] = null;
            Exec.hyprDispatch(JSON.parse(args).args, r => results[id] = r);
            return id;
        }

        function result(id: int): string {
            const r = results[id];
            return r ? JSON.stringify(r) : "pending";
        }
    }

    Component.onCompleted: {
        Log.info("shell", "starting");
        Config.load();
        ShellState.init();
        Exec.init();
        Modules.start();
        Monitors.init();
        Log.info("shell", "started");
    }
}
