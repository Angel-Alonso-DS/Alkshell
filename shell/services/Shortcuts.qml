import QtQuick
import Quickshell
import Quickshell.Hyprland

// The shell's global shortcuts (FR-LAUN-01). Hyprland only: the user binds a key to
// `hl.dsp.global("alkshell:launcher")`; the shell binds none. Instantiated once.
Scope {
    id: root

    // The launcher's shortcut was pressed (once, also when the key is held).
    signal launcherPressed

    Instantiator {
        active: Focus.hyprland

        delegate: GlobalShortcut {
            appid: "alkshell"
            name: "launcher"
            description: "Open or close the Alkshell launcher"
            onPressed: root.launcherPressed()
        }
    }
}
