
    // TEST ONLY (tests/l0/popout.sh, keys.py): appended to the real shell.qml in a throwaway copy.
    IpcHandler {
        target: "harness"

        // What the open popout shows, or null.
        function popout(): string {
            return JSON.stringify(PopoutController.surface ? PopoutController.surface.describe() : null);
        }

        // A key going down or up in the popout, as the field reports it, without its effect.
        function down(code: int): string {
            PopoutController.keyPressed({ nativeScanCode: code });
            return "{}";
        }

        function up(code: int): string {
            PopoutController.keyReleased({ nativeScanCode: code, isAutoRepeat: false });
            return "{}";
        }

        // A click on the module's block in the first bar.
        function tap(id: string): string {
            const block = Monitors.bars[0].block(id);
            if (block)
                block.activate();
            return "{}";
        }

        function key(name: string): string {
            PopoutController.key(name);
            return "{}";
        }

        function type(text: string): string {
            if (PopoutController.surface && PopoutController.surface.content)
                PopoutController.surface.content.setQuery(text);
            return "{}";
        }
    }
