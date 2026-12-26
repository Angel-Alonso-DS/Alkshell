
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
                mapped: t.visible,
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
    
        // Stage A: what a module shows ({ shown, text, tone, colour of the text }).
        function module(id: string, monitor: string): string {
            const bar = _bar(monitor);
            const block = bar ? bar.block(id) : null;
            if (!block)
                return JSON.stringify({ ok: false, error: "no block " + id });
            const item = _item(block);
            return JSON.stringify({
                ok: true,
                shown: block.shown,
                tooltipText: block.tooltipText,
                tone: block.tone,
                text: item ? _label(item).text : null,
                level: item && item.look ? item.look.tone : null,
                fontSize: item ? _label(item).font.pixelSize : null,
                color: item ? String(_label(item).color) : null,
                // Space at each side of the label.
                left: item ? Math.round(_label(item).x) : null,
                right: item ? Math.round(item.width - _label(item).x - _label(item).width) : null
            });
        }

        // The wheel over a module, in angle units (120 per notch); sway headless has no pointer.
        function wheel(id: string, delta: int, monitor: string): string {
            const bar = _bar(monitor);
            const block = bar ? bar.block(id) : null;
            const item = block ? _item(block) : null;
            if (!item || !item.wheel)
                return JSON.stringify({ ok: false, error: "no wheel on " + id });
            item.wheel(delta);
            return JSON.stringify({ ok: true });
        }

        // Stage B: how a block is drawn (dividers, background).
        function block(id: string, monitor: string): string {
            const bar = _bar(monitor);
            const b = bar ? bar.block(id) : null;
            if (!b)
                return JSON.stringify({ ok: false, error: "no block " + id });
            return JSON.stringify({
                ok: true,
                open: b.openingGlyph,
                close: b.closingGlyph,
                background: String(b.button.color),
                radius: b.button.radius,
                highlighted: b.highlighted
            });
        }

        // Where the zones and the shown blocks are, in the bar's coordinates. `visible` is the
        // part of a block its zone draws; `whole` whether that is all of it.
        function layout(monitor: string): string {
            const bar = _bar(monitor);
            if (!bar)
                return JSON.stringify({ ok: false, error: "no bar" });
            const zones = [];
            const blocks = [];
            for (const name of ["menu", "workspaces", "window", "cputemp", "memory", "cpu", "power", "time", "date", "network", "bluetooth", "mpris", "audio", "backlight", "battery", "notifications", "powermenu"]) {
                const block = bar.block(name);
                if (!block || !block.shown)
                    continue;
                const zone = block.parent.parent;
                const z = zone.mapToItem(bar.contentItem, 0, 0);
                if (!zones.some(o => o.x === z.x && o.width === zone.width))
                    zones.push({ x: z.x, width: zone.width });
                const x = block.mapToItem(bar.contentItem, 0, 0).x;
                const from = Math.max(x, z.x);
                const to = Math.min(x + block.width, z.x + zone.width);
                const item = _item(block);
                const label = item ? _label(item) : null;
                blocks.push({ id: name, x: x, width: block.width, visible: Math.max(0, to - from), from: from, to: to,
                    whole: to - from >= block.width - 0.5,
                    elided: label && label.truncated !== undefined ? label.truncated : false });
            }
            return JSON.stringify({ ok: true, width: bar.width, zones: zones.sort((a, b) => a.x - b.x), blocks: blocks });
        }

        // What the bar knows about a real pointer (tests/pointer.py).
        function seen(monitor: string): string {
            const bar = _bar(monitor);
            if (!bar)
                return JSON.stringify({ ok: false, error: "no bar" });
            return JSON.stringify({ ok: true, bar: bar.barHovered, edge: bar.edgeHovered, shown: bar.shown });
        }

        // Sway headless has no pointer: say it is over a block, the bar or the top edge.
        function pointer(target: string, over: bool, monitor: string): string {
            const bar = _bar(monitor);
            if (!bar)
                return JSON.stringify({ ok: false, error: "no bar" });
            if (target === "bar")
                bar.barHovered = over;
            else if (target === "edge")
                bar.edgeHovered = over;
            else if (bar.block(target))
                bar.block(target).hovered = over;
            else
                return JSON.stringify({ ok: false, error: "no block " + target });
            return JSON.stringify({ ok: true });
        }

        // Stage C: a left and a right click.
        function tap(id: string, monitor: string): string {
            const bar = _bar(monitor);
            const block = bar ? bar.block(id) : null;
            if (!block)
                return JSON.stringify({ ok: false, error: "no block " + id });
            block.activate();
            return JSON.stringify({ ok: true });
        }
        function secondary(id: string, monitor: string): string {
            const bar = _bar(monitor);
            const block = bar ? bar.block(id) : null;
            if (!block)
                return JSON.stringify({ ok: false, error: "no block " + id });
            block.secondaryActivate();
            return JSON.stringify({ ok: true });
        }

        function _label(item: var): var {
            return Array.from(item.children).find(c => c.font !== undefined);
        }

        // The module inside a block: the item of the Loader in the block's body.
        function _item(block: var): var {
            const loader = Array.from(block.button.children).find(c => c.source !== undefined);
            return loader ? loader.item : null;
        }
    }
