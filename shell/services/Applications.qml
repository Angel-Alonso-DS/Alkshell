pragma Singleton

import QtQuick
import Quickshell
import "../core"

// Installed applications (FR-LAUN-02): the desktop entries Quickshell reads, which leave out those with
// NoDisplay or Hidden. Nothing here may be referenced until the launcher first opens: the first use of
// DesktopEntries reads every entry and keeps it for the life of the shell (FR-LAUN-11). The list fills
// asynchronously, so bind to `entries`.
Singleton {
    readonly property var entries: Array.from(DesktopEntries.applications.values)

    function launch(entry: var): void {
        Exec.launchEntry(entry);
    }
}
