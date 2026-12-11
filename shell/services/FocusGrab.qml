import QtQuick
import Quickshell
import Quickshell.Hyprland

// Keyboard and click-outside grab for a popout window (FR-MENU-02): a HyprlandFocusGrab whose
// `windows` holds only that window. `active` is what is asked for; Focus.grabbed says whether the
// compositor really granted it. The caller must ask for it only once the window has drawn its first
// frame: asked in the same turn in which the window is created and shown, Quickshell 0.3.0 never
// activates the grab (verified on Hyprland 0.55.4; see PopoutWindow.firstFrame).
Scope {
    id: root

    property var windows: []
    property bool active: false
    // The compositor cleared the grab (click outside, another window took the focus).
    signal cleared

    onActiveChanged: Focus.grabRequested = root.active

    HyprlandFocusGrab {
        windows: root.windows
        active: root.active
        onCleared: {
            Focus.grabbed = false;
            root.cleared();
        }
        onActiveChanged: Focus.grabbed = active
    }
}
