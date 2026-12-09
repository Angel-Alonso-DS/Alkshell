.pragma library

// Pure logic of the Workspaces adapter, free of Quickshell types so the tests can call it.

// Workspaces of one monitor, ordered by id, as plain { id, active, focused } objects.
// `list` holds objects with `id`, `active`, `focused` and `monitor.name`. Ids <= 0 (special
// workspaces) are left out, as Waybar does by default.
function forMonitor(list, monitorName) {
    return list.filter(w => w && w.monitor && w.monitor.name === monitorName && Number.isInteger(w.id) && w.id > 0).sort((a, b) => a.id - b.id).map(w => ({
                id: w.id,
                active: w.active === true,
                focused: w.focused === true
            }));
}

// The Hyprland (Lua) expression that focuses workspace `id`; null unless `id` is a positive integer.
function focusExpression(id) {
    if (!Number.isInteger(id) || id <= 0)
        return null;
    return "hl.dsp.focus({ workspace = " + id + " })";
}
