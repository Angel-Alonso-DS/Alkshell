//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import "core"
import "theme"

// Startup order: Log -> Config -> ShellState -> Exec -> Modules -> Monitors -> Theme -> bars.
// ToplevelManager joins in M0; the bars in stage 2 of N2.
ShellRoot {
    Ipc {}

    Component.onCompleted: {
        Log.info("shell", "starting");
        Config.load();
        ShellState.init();
        Exec.init();
        Modules.start();
        Monitors.init();
        Theme.checkFont();
        Log.info("shell", "started (N1b core)");
    }

    Component.onDestruction: ShellState.persist()
}
