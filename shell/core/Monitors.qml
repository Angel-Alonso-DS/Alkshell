pragma Singleton

import QtQuick
import Quickshell
import "ConfigSchema.js" as Schema

// Monitor assignment (FR-CORE-08, FR-CONF-10, 11). Every screen Quickshell reports gets
// `monitors.<connector>` merged over `monitors.default`; unlisted screens use `default`;
// a listed connector that is not connected is simply never visited. The binding re-evaluates
// when a screen is connected or disconnected, with no restart.
//
// N2 creates one bar per screen with `Variants { model: Monitors.screens }` and reads
// `Monitors.settingsFor(screen.name)` in the delegate.
Singleton {
    id: root

    readonly property var screens: Quickshell.screens

    // connector -> { visibility, hideDelay, height, modules: { left, center, right } }
    readonly property var assignment: {
        const out = {};
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++)
            out[screens[i].name] = root.settingsFor(screens[i].name);
        return out;
    }

    function settingsFor(connector: string): var {
        const monitors = Config.effective.monitors;
        const merged = Schema.merge(monitors.default, connector !== "default" && monitors[connector] ? monitors[connector] : {});
        for (const zone of Modules.zones)
            merged.modules[zone] = Modules.cleanList(merged.modules[zone]);
        return merged;
    }

    property bool _started: false

    function init(): void {
        root._started = true;
        Log.info("monitors", "assignment: " + JSON.stringify(root.assignment));
    }

    // Screens connected or disconnected after startup.
    onAssignmentChanged: {
        if (root._started)
            Log.info("monitors", "assignment changed: " + JSON.stringify(root.assignment));
    }
}
