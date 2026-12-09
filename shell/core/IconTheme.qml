pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// FR-CONF-18 / S1: the icon theme comes from QS_ICON_THEME (programs.alkshell.iconTheme).
// Neither Qt nor Quickshell say anything when it does not exist (they fall back to hicolor),
// so at startup the shell looks for `icons/<theme>/index.theme` in $XDG_DATA_HOME, in every
// directory of $XDG_DATA_DIRS and in ~/.icons, and warns when it is in none. Files are read
// with FileView; no Process is involved.
Singleton {
    id: root

    // Index files to look for; empty until check() runs.
    property var candidates: []
    readonly property alias probes: probes

    function _dataDirs(): var {
        const home = Quickshell.env("HOME");
        const dataHome = Quickshell.env("XDG_DATA_HOME");
        const dirs = Quickshell.env("XDG_DATA_DIRS");
        return [dataHome ? dataHome : home + "/.local/share"].concat((dirs ? dirs : "/usr/local/share:/usr/share").split(":").filter(d => d !== ""));
    }

    // The index.theme paths where `theme` could be (also exposed for the tests).
    function pathsFor(theme: string): var {
        const out = root._dataDirs().map(d => d + "/icons/" + theme + "/index.theme");
        out.push(Quickshell.env("HOME") + "/.icons/" + theme + "/index.theme");
        return out;
    }

    function check(): void {
        const theme = Quickshell.env("QS_ICON_THEME") || "";
        if (theme === "" || theme === "hicolor")
            return;
        if (theme.indexOf("/") >= 0 || theme === "." || theme === "..") {
            Log.warn("icons", "icon theme \"" + theme + "\" is not a valid theme name; Qt falls back to hicolor");
            return;
        }
        root.candidates = root.pathsFor(theme);
        let found = false;
        for (let i = 0; i < root.candidates.length; i++) {
            const probe = probes.objectAt(i);
            // `loaded` is not set yet right after creation; text() reads the file in blocking mode
            // (empty when it is missing). A real index.theme is never empty.
            if (probe && probe.text().length > 0)
                found = true;
        }
        if (found)
            Log.info("icons", "icon theme \"" + theme + "\" found");
        else
            Log.warn("icons", "icon theme \"" + theme + "\" not found (looked for index.theme in " + root.candidates.length + " places); Qt falls back to hicolor");
    }

    // One blocking FileView per candidate: it is loaded when the file exists.
    Instantiator {
        id: probes

        model: root.candidates

        delegate: FileView {
            required property string modelData

            path: modelData
            blockLoading: true
            printErrors: false
        }
    }
}
