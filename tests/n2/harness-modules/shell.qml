//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import Quickshell.Io
import "bar"
import "core"
import "services"
import "theme"
import "modules/Format.js" as Format
import "services/WorkspaceList.js" as WorkspaceList

// TEST ONLY. Copied over shell.qml in a throwaway copy of shell/ by tests/n2/run.sh. It lays out
// the three zones of monitors.default (fake modules, no window) and exposes them, and the pure
// module logic, through a `harness` IPC target.
ShellRoot {
    Ipc {}

    Item {
        id: host

        width: 800
        height: 29

        Zone {
            id: left

            ids: Monitors.settingsFor("T").modules.left
            screenName: "T"
        }

        Zone {
            id: center

            ids: Monitors.settingsFor("T").modules.center
            screenName: "T"
        }

        Zone {
            id: right

            ids: Monitors.settingsFor("T").modules.right
            screenName: "T"
        }
    }

    // The real workspaces module, outside any bar (no Hyprland under sway).
    Loader {
        id: workspacesModule

        source: "modules/WorkspacesModule.qml"
    }

    IpcHandler {
        target: "harness"

        // The Workspaces adapter and the real workspaces module on top of it.
        function workspacesState(): string {
            const m = workspacesModule.item;
            return JSON.stringify({
                available: Workspaces.available,
                ready: Workspaces.ready,
                list: Workspaces.forMonitor("T"),
                module: m ? { available: m.available, shown: m.shown } : null
            });
        }

        // The blocks of a zone ("left", "center", "right").
        function zone(name: string): string {
            const z = name === "left" ? left : (name === "center" ? center : right);
            return JSON.stringify({
                blocks: z.blocks().map(b => ({
                            id: b.moduleId,
                            shown: b.shown,
                            tone: b.tone,
                            open: { glyph: b.openingGlyph, color: String(b.openingColor), background: String(b.openingBackground) },
                            close: { glyph: b.closingGlyph, color: String(b.closingColor) },
                            background: String(b.button.color)
                        }))
                });
        }

        // Pure module logic with injected values. `args` is {"a": [...]}; dates are
        // [year, month, day, hour, minute].
        function logic(fn: string, args: string): string {
            const a = JSON.parse(args).a;
            switch (fn) {
            case "timeText":
                return JSON.stringify(Format.timeText(new Date(a[0], a[1] - 1, a[2], a[3], a[4])));
            case "dateText":
                return JSON.stringify(Format.dateText(new Date(a[0], a[1] - 1, a[2], a[3], a[4])));
            case "battery":
                return JSON.stringify(Format.battery(a[0], a[1]));
            case "workspacesOf":
                return JSON.stringify(WorkspaceList.forMonitor(a[0], a[1]).map(w => w.id));
            case "workspaceList":
                return JSON.stringify(WorkspaceList.forMonitor(a[0], a[1]));
            case "workspaceLook":
                return JSON.stringify(Format.workspaceLook(a[0]));
            case "focusExpression":
                return JSON.stringify(WorkspaceList.focusExpression(a[0]));
            }
            return JSON.stringify("unknown function");
        }
    }

    Component.onCompleted: {
        Log.info("shell", "starting");
        Config.load();
        ShellState.init();
        Exec.init();
        Modules.start();
        Monitors.init();
        Theme.checkFont();
        Log.info("shell", "started");
    }
}
