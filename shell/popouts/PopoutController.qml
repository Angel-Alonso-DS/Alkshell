pragma Singleton

import QtQuick
import Quickshell
import "../core"
import "../services"
import "registry.js" as Registry

// Opens and closes popouts (FR-MENU-01..13). One popout at a time in the whole shell (FR-MENU-17):
// opening another closes the current one, on any monitor. The popout window itself is created
// by PopoutHost only while `current` is set (FR-MENU-09).
Singleton {
    id: root

    // Distance kept to the screen edges when a popout is near one (FR-MENU-08).
    readonly property int edgeMargin: 4

    // The open popout, or null: { id, monitor, window (the bar), item (the button, or null), left (px, in window
    // coordinates, when it opened; the window follows the button after that),
    // width, originX/originY (the bar window's origin, global), module ([x, y, w, h] global, or null) }.
    // Replaced as a whole, never edited.
    property var current: null
    readonly property string openId: root.current ? root.current.id : ""
    readonly property string openMonitor: root.current ? root.current.monitor : ""

    // The monitor whose bar the open popout shows even if hidden (FR-BAR-06), or "".
    readonly property string revealMonitor: root.current && Registry.revealsBar(root.current.id) ? root.current.monitor : ""
    // Emitted before a popout closes, while it still counts as open.
    signal aboutToClose(string id, string monitor, string reason)

    // What `shell status` reports about the open popout (null when none): the grab as asked for and
    // as granted by the compositor.
    readonly property var status: root.current ? { id: root.current.id, monitor: root.current.monitor, grab: { requested: Focus.grabRequested, active: Focus.grabbed } } : null

    // The live popout window (set by PopoutWindow), for keys and for the tests.
    property var surface: null

    // Keys down in the popout, by scan code, and the reason of a close waiting for them to be released.
    // A popout closed by a key stays until then: closing at the press gives the next window a key still
    // down (Wayland), which XWayland repeats.
    readonly property var held: new Set()
    property string closing: ""

    function error(message: string): var {
        return { ok: false, error: message };
    }

    function known(id: string): bool {
        return Object.prototype.hasOwnProperty.call(Registry.POPOUTS, id);
    }

    // The bar of a monitor, or null.
    function barOf(monitor: string): var {
        for (const bar of Monitors.bars) {
            if (bar !== null && bar !== undefined && bar.screen.name === monitor)
                return bar;
        }
        return null;
    }

    // Monitor to open on: the one asked for, else the active one, else the first bar's.
    // `hiddenOk`: the popout shows a hidden bar. Returns { ok, monitor } or an error.
    function chooseMonitor(monitor: string, hiddenOk: bool): var {
        if (monitor !== "") {
            const bar = root.barOf(monitor);
            if (bar === null)
                return root.error("no bar on monitor \"" + monitor + "\"");
            return bar.shown || hiddenOk ? { ok: true, monitor: monitor } : root.error("the bar on monitor \"" + monitor + "\" is hidden");
        }
        const active = Focus.activeMonitor;
        const current = active !== "" ? root.barOf(active) : null;
        if (current !== null) {
            // A popout hangs from its bar: there is nothing to anchor to while it is hidden.
            return current.shown || hiddenOk ? { ok: true, monitor: active } : root.error("the bar on monitor \"" + active + "\" is hidden");
        }
        const first = Monitors.bars.find(b => b !== null && b !== undefined && (hiddenOk || b.shown));
        if (!first)
            return root.error(Monitors.bars.some(b => b !== null && b !== undefined) ? "every bar is hidden" : "there is no bar to anchor the popout to");
        Log.info("popout", active === "" ? "the compositor does not report an active monitor; using " + first.screen.name : "the active monitor " + active + " has no bar; using " + first.screen.name);
        return { ok: true, monitor: first.screen.name };
    }

    // Width of a popout: `popouts.<id>.width`, else its default.
    function widthOf(id: string): int {
        const entry = Registry.POPOUTS[id];
        const natural = typeof entry.width === "function" ? entry.width(Config.effective) : entry.width;
        const configured = Config.effective.popouts[id];
        if (!configured || !configured.width)
            return natural;
        if (entry.minimum && configured.width < natural) {
            Log.warn("popout", "popouts." + id + ".width " + configured.width + " is narrower than its content (" + natural + "); ignored");
            return natural;
        }
        return configured.width;
    }

    // Opens popout `id` on `monitor` ("" = the active one). `item` is the module's button, or
    // null when there is none (IPC): without a button the popout is centred on the bar.
    // FR-MENU-08: it hangs from the bottom edge of the bar, centred under the button (or the bar)
    // and moved inwards to keep `edgeMargin` from the screen edges. Returns { ok, id, monitor }.
    function open(id: string, monitor: string, item: var): var {
        if (!root.known(id))
            return root.error("unknown popout \"" + id + "\"");
        const state = Modules.capabilityState(Registry.POPOUTS[id].module);
        if (state !== "available")
            return root.error("popout \"" + id + "\" is not available (" + (state === "pending" ? "its service has not answered yet" : "its capability is missing") + ")");
        const chosen = root.chooseMonitor(monitor, Registry.revealsBar(id));
        if (!chosen.ok)
            return chosen;
        if (root.current && root.current.id === id && root.current.monitor === chosen.monitor)
            return { ok: true, id: id, monitor: chosen.monitor };

        const bar = root.barOf(chosen.monitor);
        const width = root.widthOf(id);
        const center = item ? bar.contentItem.mapFromItem(item, item.width / 2, 0).x : bar.width / 2;
        const left = Math.max(0, Math.min(center - width / 2, bar.width - width));

        // Global coordinates (FR-MENU-08): the bar window's origin on the layout, the module's
        // rectangle (null without a button) and, from `left`, the popout's.
        const originX = bar.screen.x + bar.margins.left;
        const originY = bar.screen.y + bar.margins.top;
        let module = null;
        if (item) {
            const p = bar.contentItem.mapFromItem(item, 0, 0);
            module = [Math.round(originX + p.x), Math.round(originY + p.y), Math.round(item.width), Math.round(item.height)];
        }

        const first = root.current === null;
        if (!first)
            root._close("replaced");
        // May map the bar again: after the old popup is gone and before the new one exists.
        bar.prepare(Registry.revealsBar(id));
        Focus.opened(first);
        root.current = { id: id, monitor: chosen.monitor, window: bar, item: item, left: left, width: width, originX: originX, originY: originY, module: module };
        Log.info("popout", "open id=" + id + " monitor=" + chosen.monitor);
        grabCheck.restart();
        return { ok: true, id: id, monitor: chosen.monitor };
    }

    // Closes the popout when `id` is the open one (on `monitor`, if given), otherwise opens it.
    function toggle(id: string, monitor: string, item: var): var {
        const cur = root.current;
        if (cur && cur.id === id && (monitor === "" || cur.monitor === monitor))
            return root.close("toggle");
        return root.open(id, monitor, item);
    }

    // Reasons: escape, button, toggle, ipc, launch, grab-cleared, bar-hidden, error.
    function close(reason: string): var {
        const cur = root.current;
        root._close(reason);
        return { ok: true, closed: cur !== null, id: cur ? cur.id : "", monitor: cur ? cur.monitor : "" };
    }

    function _close(reason: string): void {
        const cur = root.current;
        if (cur === null)
            return;
        root.aboutToClose(cur.id, cur.monitor, reason);
        root.current = null;
        root.held.clear();
        root.closing = "";
        releaseIdle.stop();
        releaseLimit.stop();
        Log.info("popout", "close id=" + cur.id + " monitor=" + cur.monitor + " reason=" + reason);
        Focus.closed(reason);
    }

    // At every opening: 300 ms later the grab must be active, otherwise the popout gets no keyboard
    // and no click-outside close. The reason is the same whatever the compositor is, so there is no
    // compositor-specific branch (FR-COMP-10); where the protocol is missing, this is what it says.
    Timer {
        id: grabCheck

        interval: 300
        onTriggered: {
            const cur = root.current;
            if (cur !== null && !Focus.grabbed)
                Log.warn("popout", "the focus grab is not active 300 ms after opening id=" + cur.id + " monitor=" + cur.monitor + ": the popout gets no keyboard focus and no click-outside close");
        }
    }

    // The compositor cleared the focus grab (a click outside).
    function grabCleared(): void {
        root._close("grab-cleared");
    }

    // The window could not be created: the shell goes on with the popout closed (FR-MENU-09).
    function windowFailed(reason: string): void {
        Log.error("popout", "cannot create the popout window: " + reason);
        // Closed on the next turn: the failure is reported from inside the Loader's own load,
        // and changing `current` there would loop on the Loader's `active` binding.
        const failed = root.current;
        Qt.callLater(() => {
            if (root.current === failed)
                root._close("error");
        });
    }

    // Every press and release the popout gets, auto-repeats included.
    function keyPressed(event: var): void {
        root.held.add(event.nativeScanCode);
        if (root.closing !== "")
            releaseIdle.restart();
    }

    function keyReleased(event: var): void {
        if (event.isAutoRepeat)
            return;
        root.held.delete(event.nativeScanCode);
        if (root.closing !== "" && root.held.size === 0)
            root._close(root.closing);
    }

    // Closes for a key: at once if none is down (the tests force keys), else when the last is released.
    function closeByKey(reason: string): void {
        if (root.current === null || root.closing !== "")
            return;
        if (root.held.size === 0) {
            root._close(reason);
            return;
        }
        root.closing = reason;
        releaseIdle.restart();
        releaseLimit.restart();
    }

    // The release may never come, and the popout must not keep the keyboard: it closes after a time
    // with no press (a held key repeats, which starts it again; longer than the usual repeat delay)...
    Timer {
        id: releaseIdle

        interval: 1500
        onTriggered: root._close(root.closing)
    }

    // ...and in any case after this.
    Timer {
        id: releaseLimit

        interval: 10000
        onTriggered: root._close(root.closing)
    }

    // A key reached the popout: Escape closes, the rest goes to the popout's content.
    // `name` is Escape, Up, Down, Left, Right, Return or Enter; the launcher adds Next and Previous.
    function key(name: string): void {
        if (root.closing !== "")
            return;
        if (name === "Escape")
            root.closeByKey("escape");
        else if (root.surface)
            root.surface.handleKey(name);
    }
}
