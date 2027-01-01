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

    // Bar windows created by shell.qml (live references; null once destroyed).
    property var bars: []

    function reportBar(window: var): void {
        root.bars = root.bars.concat([window]);
    }

    // A bar is being destroyed (its monitor went away): without this the list keeps a dead reference
    // and `barGeometry` throws on it.
    function dropBar(window: var): void {
        root.bars = root.bars.filter(b => b !== window);
    }

    // Connector, width and height the compositor gave each existing bar.
    function barGeometry(): var {
        return root.bars.filter(b => b !== null && b !== undefined).map(b => ({ screen: b.screen.name, width: b.width, height: b.height, visible: b.shown, mapped: b.visible, indicator: b.indicatorState, zones: b.zoneState, blocks: b.boxes() }));
    }

    // FR-COMP-11: the active renderer, logged once, when the first window reports it.
    property bool _rendererLogged: false

    function logRenderer(name: string): void {
        if (root._rendererLogged || name === "")
            return;
        root._rendererLogged = true;
        Log.info("shell", "renderer: " + name);
    }

    property bool _started: false
    property string _logged: ""

    function init(): void {
        root._started = true;
        root._logged = JSON.stringify(root.assignment);
        Log.info("monitors", "assignment: " + root._logged);
    }

    // Screens connected or disconnected after startup (the binding also re-evaluates when the
    // configuration object is replaced; only a real difference is logged).
    onAssignmentChanged: {
        const now = JSON.stringify(root.assignment);
        if (root._started && now !== root._logged) {
            root._logged = now;
            Log.info("monitors", "assignment changed: " + now);
        }
    }
}
