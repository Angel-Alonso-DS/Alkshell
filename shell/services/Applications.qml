pragma Singleton

import QtQuick
import Quickshell
import "../core"

// Installed applications (FR-LAUN-02): the desktop entries Quickshell reads, which leave out those with
// NoDisplay or Hidden, without those listed in `launcher.hidden`. Nothing here may be referenced until the launcher first opens: the first use of
// DesktopEntries reads every entry and keeps it for the life of the shell (FR-LAUN-11). The list fills
// asynchronously, so bind to `entries`.
Singleton {
    id: root

    // Quickshell adds the entries one at a time, all in one turn: `entries` follows at the end of it, so
    // the grid is built once and not once per application.
    property var entries: []
    // An id in `launcher.hidden` with no entry is not an error.
    readonly property var _read: Array.from(DesktopEntries.applications.values).filter(e => Config.effective.launcher.hidden.indexOf(e.id) < 0)

    on_ReadChanged: Qt.callLater(root._publish)
    Component.onCompleted: Qt.callLater(root._publish)

    function _publish(): void {
        root.entries = root._read;
        Log.debug("launcher", "application list: " + root.entries.length + " entries");
    }

    function launch(entry: var): void {
        Exec.launchEntry(entry);
    }
}
