import QtQuick
import Quickshell.Io

// IPC target `debug`: only with ALKSHELL_DEBUG=1, never in the normal catalogue (FR-SEC-07). It runs
// the JavaScript garbage collector, so a memory measurement can tell garbage not yet collected from a
// leak. It takes no argument and changes no state of the shell.
IpcHandler {
    enabled: Log.debugEnabled
    target: "debug"

    function collect(): string {
        gc();
        return JSON.stringify({
            ok: true
        });
    }
}
