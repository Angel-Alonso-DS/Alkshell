pragma Singleton

import QtQuick
import Quickshell
import "../core"
import "../popouts"
import "../services"

// Whether each bar is shown (FR-BAR-06): "always" starts shown, "onDemand" and "auto" hidden; then
// whatever the `bar` IPC target or, in "auto", the pointer asked for. Not saved across restarts.
Singleton {
    id: root

    // connector -> what IPC asked for. Replaced as a whole, never edited.
    property var requested: ({})

    // `bar.open` on a bar that may already be shown: "auto" bars restart their countdown.
    signal opened(string screenName)

    function visibleOn(screenName: string, visibility: string): bool {
        const asked = root.requested[screenName];
        return asked !== undefined ? asked : visibility === "always";
    }

    // `value`: true, false, or null to toggle; `monitor` "" is the active one. Returns
    // { ok, monitor, visible } or an error that changes nothing.
    function set(monitor: string, value: var): var {
        const bars = Monitors.bars.filter(b => b !== null && b !== undefined);
        let bar = bars.find(b => b.screen.name === (monitor !== "" ? monitor : Focus.activeMonitor));
        if (!bar && monitor !== "")
            return { ok: false, error: "no bar on monitor \"" + monitor + "\"" };
        if (!bar)
            bar = bars[0];
        if (!bar)
            return { ok: false, error: "there is no bar" };
        const name = bar.screen.name;
        const visible = value === null ? !bar.shown : value;
        // Also a hidden bar that the launcher is showing: `bar.close` closes both (FR-BAR-06).
        if (!visible && PopoutController.openMonitor === name)
            PopoutController.close("bar-hidden");
        if (visible !== bar.shown) {
            const next = Object.assign({}, root.requested);
            next[name] = visible;
            root.requested = next;
            Log.info("bar", (visible ? "shown" : "hidden") + " monitor=" + name);
        }
        if (value === true)
            root.opened(name);
        return { ok: true, monitor: name, visible: visible };
    }
}
