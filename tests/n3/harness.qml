
    // TEST ONLY (tests/n3/run.sh): a `harness` IPC target appended to the real shell.qml in a
    // throwaway copy of shell/. The headless compositor has no pointer, so the hover of FR-BAR-11
    // is forced by calling what the block's HoverHandler calls: Tooltip.request / release.
    IpcHandler {
        target: "harness"

        function _bar(monitor: string): var {
            return Monitors.bars.find(b => b && (monitor === "" || b.screen.name === monitor));
        }

        // Forces the hover of module `id`: the tooltip asks for its text, as the HoverHandler would.
        function hover(id: string, monitor: string): string {
            const bar = _bar(monitor);
            const block = bar ? bar.block(id) : null;
            if (!block)
                return JSON.stringify({ ok: false, error: "no block " + id });
            if (block.tooltipText === "")
                return JSON.stringify({ ok: false, error: "the module has no tooltip text" });
            block.tooltip.request(block.button, block.tooltipText);
            return JSON.stringify({ ok: true });
        }

        // Forces the pointer leaving module `id`.
        function leave(id: string, monitor: string): string {
            const bar = _bar(monitor);
            const block = bar ? bar.block(id) : null;
            if (!block)
                return JSON.stringify({ ok: false, error: "no block " + id });
            block.tooltip.release(block.button);
            return JSON.stringify({ ok: true });
        }

        // The tooltip of the bar and the module's button (bar coordinates), for the screenshot checks.
        function state(id: string, monitor: string): string {
            const bar = _bar(monitor);
            const block = bar ? bar.block(id) : null;
            if (!block)
                return JSON.stringify({ ok: false, error: "no block " + id });
            const p = block.button.mapToItem(bar.contentItem, 0, 0);
            const t = block.tooltip;
            return JSON.stringify({
                ok: true,
                shown: t.shown,
                text: t.text,
                tooltipText: block.tooltipText,
                width: t.width,
                height: t.height,
                barX: Theme.sideMargin,
                barHeight: bar.height,
                button: { x: p.x, y: p.y, width: block.button.width, height: block.button.height }
            });
        }

        // Format.time12Text of a local date-time.
        function format12(y: int, mo: int, d: int, h: int, mi: int): string {
            return JSON.stringify(Format.time12Text(new Date(y, mo - 1, d, h, mi)));
        }
    }
