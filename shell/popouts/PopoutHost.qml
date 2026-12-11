import QtQuick
import Quickshell
import "../core"

// Creates the popout window while a popout is open and destroys it when it closes (FR-MENU-09:
// closed, the popout does not exist). A Loader (QtQuick) contains a failure to create the
// window, as it does for the bars: the shell and IPC stay up and the error is logged. A
// LazyLoader does not contain it (verified with PanelWindow, Quickshell 0.3.0; see shell.qml).
Scope {
    Loader {
        id: loader

        active: PopoutController.current !== null
        source: "PopoutWindow.qml"
        onLoaded: item.show()
        onStatusChanged: {
            if (status === Loader.Error)
                PopoutController.windowFailed(Qt.createComponent(source).errorString());
        }
    }
}
