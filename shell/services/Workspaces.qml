pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../core"
import "WorkspaceList.js" as List

// Hyprland workspaces, normalized (NFR-MNT-02: the modules never touch Quickshell.Hyprland).
Singleton {
    id: root

    // Workspaces of one monitor, ordered by id and without special ones: [{ id, active, focused }].
    // Call it from a binding: it re-evaluates when Hyprland's workspaces change.
    function forMonitor(monitorName: string): var {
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
