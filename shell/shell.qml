//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import "core"

// Startup order (etapa 3): Log -> Config -> ShellState -> Exec -> Modules -> Monitors.
// ToplevelManager, Theme and the bars join in later milestones.
ShellRoot {
    Ipc {}

    Component.onCompleted: {
        Log.info("shell", "starting");
        Config.load();
        ShellState.init();
        Exec.init();
        Modules.start();
        Monitors.init();
        Log.info("shell", "started (N1b core)");
    }

    Component.onDestruction: ShellState.persist()
}
