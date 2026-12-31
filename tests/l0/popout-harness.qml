
    // TEST ONLY (tests/l0/popout.sh, keys.py): appended to the real shell.qml in a throwaway copy.
    IpcHandler {
        target: "harness"

        // What the open popout shows, or null.
        function popout(): string {
            return JSON.stringify(PopoutController.surface ? PopoutController.surface.describe() : null);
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
