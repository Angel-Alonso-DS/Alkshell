import QtQuick
import Quickshell
import Quickshell.Hyprland

// Keyboard and click-outside grab for a popout window (FR-MENU-02): a HyprlandFocusGrab whose
// `windows` holds only that window. Where the compositor lacks hyprland_focus_grab_v1 the grab
// never becomes active and nothing else changes (Focus.closed logs it once).
Scope {
    id: root

    property var windows: []
    property bool active: false
    // The compositor cleared the grab (click outside, another window took the focus).
    signal cleared

    HyprlandFocusGrab {
        windows: root.windows
        active: root.active
        onCleared: {
            Focus.grabbed = false;
            root.cleared();
        }
        onActiveChanged: {
            if (active) {
                Focus.grabbed = true;
                Focus.grabSeen = true;
            }
        }
    }
}
