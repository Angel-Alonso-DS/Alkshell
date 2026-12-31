//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import "bar"
import "core"
import "core/Version.js" as Version
import "popouts"
import "services"
import "theme"

// Startup order: Log -> Config -> ShellState -> PowerProfiles -> Backlight -> ToplevelManager (Focus)
// -> Modules -> Monitors -> Theme -> bars. The popout window only exists while a popout is open.
ShellRoot {
    id: root

    // Set once the core is up, so the bars start last.
    property bool coreReady: false

    Ipc {
        popout: PopoutController.status
    }
    DebugIpc {}
    PowerIpc {}
    PopoutIpc {}
    LauncherIpc {}
    BarIpc {}
    ActivateIpc {
        moduleId: "menu"
        defaultAction: "popout"
    }
    ActivateIpc {
        moduleId: "network"
    }
    ActivateIpc {
        moduleId: "bluetooth"
    }
    NotificationsIpc {}
    PopoutHost {}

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
        if (Version.outside(Quickshell.hasVersion ? (major, minor) => Quickshell.hasVersion(major, minor) : null))
            Log.warn("shell", "this Quickshell is outside the supported range (" + Version.RANGE + "); Alkshell may not work");
        Config.load();
        ShellState.init();
        PowerProfiles.init();
        Backlight.init();
        Audio.init();
        NetworkStatus.init();
        BluetoothStatus.init();
        SwayNc.init();
        Focus.init();
        Modules.start();
        Monitors.init();
        Theme.checkFont();
        IconTheme.check();
        root.coreReady = true;
        Log.info("shell", "started");
    }

    Component.onDestruction: ShellState.persist()
}
