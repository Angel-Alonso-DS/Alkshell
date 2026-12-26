pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Wayland

// The focused window, normalized (NFR-MNT-02). Event-driven: nothing is polled.
Singleton {
    readonly property var toplevel: ToplevelManager.activeToplevel
    // "" without a focused window.
    readonly property string title: toplevel ? toplevel.title : ""
}
