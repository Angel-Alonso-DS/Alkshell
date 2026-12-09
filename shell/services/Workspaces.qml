pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../core"
import "WorkspaceList.js" as List

// Hyprland workspaces, normalized (NFR-MNT-02: the modules never touch Quickshell.Hyprland).
Singleton {
    id: root

    // There is a Hyprland session (Quickshell connects through HYPRLAND_INSTANCE_SIGNATURE). While
    // it is false `Hyprland` is never touched, so no connection is attempted and nothing is logged.
    readonly property bool available: {
        const signature = Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE");
        return signature !== null && signature !== undefined && signature !== "";
    }
    // Hyprland answered: its workspace list has values. The singleton connects lazily on first
    // access and fills the list asynchronously, so before this the lists are empty, not final.
    readonly property bool ready: root.available && Hyprland.workspaces.values.length > 0

    // Workspaces of one monitor, ordered by id and without special ones: [{ id, active, focused }].
    // Empty until `ready`. Call it from a binding: it re-evaluates when Hyprland's workspaces change.
    function forMonitor(monitorName: string): var {
        if (!root.ready)
            return [];
        return List.forMonitor(Hyprland.workspaces.values, monitorName);
    }

    // Focuses workspace `id` (a positive integer) with a Lua `hl.dsp.focus` expression. Returns
    // false, without running anything, for any other value.
    function focus(id: var): bool {
        const expression = List.focusExpression(id);
        if (expression === null)
            return false;
        Exec.hyprDispatch([expression], null);
        return true;
    }
}
