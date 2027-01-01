pragma Singleton

import QtQuick
import Quickshell
import "../core"

// Installed applications (FR-LAUN-02): the desktop entries Quickshell reads, which leave out those with
// NoDisplay or Hidden, without those listed in `launcher.hidden`. Nothing here may be referenced until the launcher first opens: the first use of
// DesktopEntries reads every entry and keeps it for the life of the shell (FR-LAUN-11). The list fills
// asynchronously, so bind to `entries`.
Singleton {
    // An id in `launcher.hidden` with no entry is not an error.
    readonly property var entries: Array.from(DesktopEntries.applications.values).filter(e => Config.effective.launcher.hidden.indexOf(e.id) < 0)

    function launch(entry: var): void {
        Exec.launchEntry(entry);
    }
}
