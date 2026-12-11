
    // TEST ONLY (tests/m0/popouts.sh): a `harness` IPC target appended to the real shell.qml in a
    // throwaway copy of shell/. It reaches the same functions the UI calls (a click is
    // Block.activate(), a key is PopoutController.key(), a cleared grab is
    // PopoutController.grabCleared()): the headless compositor has no pointer, and the popup gets no
    // keyboard focus without the Hyprland focus grab.
    IpcHandler {
        target: "harness"

        function _bar(monitor: string): var {
            return Monitors.bars.find(b => b && (monitor === "" || b.screen.name === monitor));
        }

        // A click on the module's block.
        function tap(id: string, monitor: string): string {
            const bar = _bar(monitor);
            const block = bar ? bar.block(id) : null;
            if (!block)
                return JSON.stringify({ ok: false, error: "no block " + id });
            block.activate();
            return JSON.stringify({ ok: true });
        }

        // Where the module's button is, in the bar's own coordinates.
        function button(id: string, monitor: string): string {
            const bar = _bar(monitor);
            const block = bar ? bar.block(id) : null;
            if (!block)
                return JSON.stringify({ ok: false, error: "no block " + id });
            const p = block.button.mapToItem(bar.contentItem, 0, 0);
            return JSON.stringify({ ok: true, x: p.x, y: p.y, width: block.button.width, height: block.button.height, barWidth: bar.width, barHeight: bar.height });
        }

        // What the open popout shows (null when none is open).
        function popout(): string {
            return JSON.stringify(PopoutController.surface ? PopoutController.surface.describe() : null);
        }

        function key(name: string): string {
            PopoutController.key(name);
            return JSON.stringify({ ok: true });
        }

        // Sets the fake clock (services/Clock.qml of the overlay) to a local date-time, ISO format.
        function setNow(iso: string): string {
            const d = new Date(iso);
            if (isNaN(d.getTime()))
                return JSON.stringify({ ok: false, error: "bad date " + iso });
            Clock.now = d;
            return JSON.stringify({ ok: true });
        }

        function grabCleared(): string {
            PopoutController.grabCleared();
            return JSON.stringify({ ok: true });
        }
    }
}
