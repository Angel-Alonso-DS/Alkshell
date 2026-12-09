//@ pragma ShellId alkshell
//@ pragma AppId alkshell
//@ pragma StateDir $BASE/alkshell
import QtQuick
import Quickshell
import Quickshell.Io
import "core"
import "theme"

// TEST ONLY. Copied over shell.qml in a throwaway copy of shell/ by tests/n2/run.sh. It mirrors
// the real startup without bars and adds a `harness` IPC target that measures text with the
// theme font (FR-CONF-19).
ShellRoot {
    Ipc {}

    TextMetrics {
        id: glyph

        text: ""
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
    }

    IpcHandler {
        target: "harness"

        // Width of U+E0B6 in the theme font and the family Qt resolved for it.
        function font(): string {
            return JSON.stringify({ width: glyph.width, configured: Theme.fontFamily, resolved: Theme.resolvedFont });
        }

        // Effective profile values and the bar opacity derived from them.
        function theme(): string {
            return JSON.stringify({ profile: Config.effective.profile, values: Theme.effectiveProfile, barOpacity: Theme.barOpacity });
        }
    }

    Component.onCompleted: {
        Log.info("shell", "starting");
        Config.load();
        ShellState.init();
        Exec.init();
        Modules.start();
        Monitors.init();
        Theme.checkFont();
        Log.info("shell", "started");
    }
}
