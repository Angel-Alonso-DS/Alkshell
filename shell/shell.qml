//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import "core"
import "services"
import "theme"

// Startup order: Log -> Config -> ShellState -> Exec -> PowerProfiles -> Modules -> Monitors -> Theme -> bars.
// ToplevelManager joins in M0.
ShellRoot {
    id: root

    // Set once the core is up, so the bars start last.
    property bool coreReady: false

    Ipc {}
    PowerIpc {}

    Variants {
        model: root.coreReady ? Monitors.screens : []

        // A Loader (QtQuick) contains the failure to create a PanelWindow (for instance, no
        // layer-shell backend): the shell and IPC stay up and the error is logged. A
        // LazyLoader does not contain it: the whole configuration fails to load.
        Loader {
            id: barLoader

            required property var modelData

            Component.onCompleted: barLoader.setSource("bar/Bar.qml", { screen: barLoader.modelData })
            onLoaded: Monitors.reportBar(item)
            onStatusChanged: {
                if (status === Loader.Error)
                    Log.error("bar", "cannot create the bar for \"" + modelData.name + "\": " + Qt.createComponent("bar/Bar.qml").errorString());
            }
        }
    }

    Component.onCompleted: {
        Log.info("shell", "starting");
        Config.load();
        ShellState.init();
        Exec.init();
        PowerProfiles.init();
        Modules.start();
        Monitors.init();
        Theme.checkFont();
        IconTheme.check();
        root.coreReady = true;
        Log.info("shell", "started");
    }

    Component.onDestruction: ShellState.persist()
}
