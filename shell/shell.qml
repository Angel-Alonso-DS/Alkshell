//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import "bar"
import "core"
import "theme"

// Startup order: Log -> Config -> ShellState -> Exec -> Modules -> Monitors -> Theme -> bars.
// ToplevelManager joins in M0.
ShellRoot {
    id: root

    // Set once the core is up, so the bars start last.
    property bool coreReady: false

    Ipc {}

    Variants {
        model: root.coreReady ? Monitors.screens : []

        Bar {
            required property var modelData

            screen: modelData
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
        root.coreReady = true;
        Log.info("shell", "started");
    }

    Component.onDestruction: ShellState.persist()
}
