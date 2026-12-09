pragma Singleton

import QtQuick
import Quickshell

// Configuration and module problems: what `shell errors` lists and what the bar indicator
// counts (FR-CONF-07). One definition for both.
Singleton {
    id: root

    readonly property var list: Config.issues.concat(Modules.problems)
    readonly property int count: root.list.length
    // True when any entry has level "error" (otherwise they are all warnings).
    readonly property bool hasError: root.list.some(p => p.level === "error")
}
