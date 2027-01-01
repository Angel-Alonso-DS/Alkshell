pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "../core"

// Window focus around popouts, normalized (NFR-MNT-02: the UI never touches Quickshell.Hyprland
// or runs commands). Two optional compositor capabilities, both detected by use and never by the
// compositor's name (FR-COMP-10): the Hyprland focus grab (FocusGrab.qml) and the toplevel list
// (ToplevelManager). Without either, a popout still opens (FR-MENU-02, FR-MENU-05, FR-MENU-06);
// PopoutController warns, at every opening, when the grab is not active 300 ms later.
Singleton {
    id: root

    // FR-MENU-05, S3 (provisional): wait this long after a grab-cleared before looking at the focus.
    readonly property int restoreDelay: 150

    // There is a Hyprland session (as in Workspaces). While it is false `Hyprland` is not touched.
    readonly property bool hyprland: {
        const signature = Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE");
        return signature !== null && signature !== undefined && signature !== "";
    }
    // Connector of the focused monitor, or "" when the compositor does not say.
    readonly property string activeMonitor: root.hyprland && Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""

    // Whether the workspace shown on `monitor` has a fullscreen window (Hyprland counts a maximized
    // one too). Reactive when read in a binding.
    function fullscreenOn(monitor: string): bool {
        if (!root.hyprland)
            return false;
        const found = Hyprland.monitors.values.find(m => m.name === monitor);
        return found !== undefined && found.activeWorkspace !== null && found.activeWorkspace.hasFullscreen;
    }

    // The grab of the popout that is open right now: asked for (once its window drew a frame) and
    // actually active (set by FocusGrab). Never inferred from an earlier popout.
    property bool grabRequested: false
    property bool grabbed: false

    // The window that was active when the popout opened (a Toplevel, or null).
    property var _saved: null

    // FR-MENU-06: touching ToplevelManager at startup makes Quickshell bind the protocol, so the
    // list fills while the shell starts. There is no signal for "populated"; the list simply
    // contains what the compositor has sent so far.
    function init(): void {
        const count = ToplevelManager.toplevels.values.length;
        Log.info("focus", "toplevel manager initialized (" + count + " windows known so far)");
        Capabilities.register("focus", () => ({
                    available: true,
                    grabActive: root.grabbed,
                    toplevels: ToplevelManager.toplevels.values.length,
                    activeWindow: ToplevelManager.activeToplevel !== null
                }));
    }

    // A popout opened (`first`: no other was open, so the active window is still the user's).
    function opened(first: bool): void {
        restoreTimer.stop();
        root.grabbed = false;
        root.grabRequested = false;
        if (!first)
            return;
        root._saved = ToplevelManager.activeToplevel;
        if (root._saved === null)
            Log.info("focus", "no active window when the popout opened; nothing will be restored");
        else
            Log.info("focus", "saved the active window (" + root._saved.appId + ")");
    }

    // A popout closed. `reason` "grab-cleared" restores the saved window if the focus ended up
    // on nothing (FR-MENU-05); every other reason leaves the focus alone.
    function closed(reason: string): void {
        root.grabbed = false;
        root.grabRequested = false;
        if (reason === "grab-cleared")
            restoreTimer.restart();
        else if (reason !== "replaced")
            root._saved = null;
    }

    function _restore(): void {
        const saved = root._saved;
        root._saved = null;
        if (saved === null) {
            Log.info("focus", "grab cleared; no saved window, nothing restored");
            return;
        }
        Exec.run(["hyprctl", "-j", "activewindow"], result => {
            if (!result.started || result.exitCode !== 0) {
                Log.warn("focus", "cannot ask the compositor for the active window; the saved window is not restored");
                return;
            }
            let active = false;
            try {
                const window = JSON.parse(result.stdout);
                active = window !== null && typeof window === "object" && typeof window.address === "string" && window.address !== "";
            } catch (e) {
                Log.warn("focus", "unexpected output of hyprctl -j activewindow; the saved window is not restored");
                return;
            }
            if (active) {
                Log.info("focus", "another window is active; the saved window is not restored");
                return;
            }
            const alive = ToplevelManager.toplevels.values.some(t => t === saved);
            if (!alive) {
                Log.info("focus", "the saved window no longer exists; nothing restored");
                return;
            }
            saved.activate();
            Log.info("focus", "no window was active; restored the saved one (" + saved.appId + ")");
        });
    }

    Timer {
        id: restoreTimer

        interval: root.restoreDelay
        onTriggered: root._restore()
    }
}
