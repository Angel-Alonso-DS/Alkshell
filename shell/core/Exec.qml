pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The only place that creates a Process or calls execDetached (NFR-MNT-02, FR-SEC-02).
// Everything is a program plus arguments: there is no shell and no string concatenation.
// Nothing here is exposed through IPC (FR-SEC-07).
Singleton {
    id: root

    readonly property var terminal: Config.effective.exec.terminal

    // Session detection finished, and whether the session is managed by UWSM.
    property bool detected: false
    property bool uwsm: false

    property var _pending: []

    // Detects the session type. A session is UWSM's when a wayland-wm@*.service is active
    // (the unit UWSM creates for the compositor) and `uwsm` runs. `uwsm check is-active`
    // without arguments is not used: it also matches any graphical-session.target.
    function init(): void {
        root.run(["systemctl", "--user", "is-active", "--quiet", "wayland-wm@*.service"], managed => {
            if (!managed.started || managed.exitCode !== 0)
                return root._detectionDone(false);
            root.run(["uwsm", "--version"], version => root._detectionDone(version.started && version.exitCode === 0));
        });
    }

    function _detectionDone(uwsm: bool): void {
        root.uwsm = uwsm;
        root.detected = true;
        Log.info("exec", "session " + (uwsm ? "managed by UWSM: applications start with `uwsm app --`" : "not managed by UWSM: applications start with `systemd-run --user --scope --`"));
        const pending = root._pending;
        root._pending = [];
        for (const launch of pending)
            root._spawn(launch.label, launch.argv, launch.workingDirectory);
    }

    // Runs `argv` and calls `callback({ started, exitCode, stdout, stderr })` when it ends.
    // `started` is false when the program could not be executed. With `owner` (for example
    // "adapter:audio"), a command that fails to start or exits non-zero leaves an error
    // attributed to that owner (FR-CORE-09).
    // `owner` is optional, so it is untyped: a typed string would turn a missing value into "undefined".
    function run(argv: var, callback: var, owner: var): void {
        Log.info("exec", "run " + JSON.stringify(argv));
        const process = runner.createObject(root, { argv: argv, callback: callback, owner: owner ? owner : "" });
        process.command = argv;
        process.running = true;
    }

    // Runs a long-lived `argv`, calling `onLine(line)` for each line of its output and `onEnd()`
    // once it stops (or could not start). It ends with the shell in the unit (the cgroup) and on an
    // orderly exit (`quickshell kill`); a signal runs no QML, so run by hand and killed by signal its
    // child is left running until it next writes (a script that kills an instance must kill the tree).
    function subscribe(argv: var, onLine: var, onEnd: var): void {
        Log.info("exec", "subscribe " + JSON.stringify(argv));
        const process = listener.createObject(root, { argv: argv, onLine: onLine, onEnd: onEnd });
        process.command = argv;
        process.running = true;
    }

    // Runs `argv` in a transient service of the user manager: it gets the session's environment (the
    // unit's PATH is reduced) and is outside the shell's cgroup, so restarting the shell does not stop
    // it. `env --` looks the program up in that PATH. Nothing is expanded, and the exit code comes
    // back (`--wait`); its output goes to the journal of the transient unit.
    readonly property var _actionPrefix: ["systemd-run", "--user", "--quiet", "--collect", "--wait", "--expand-environment=no", "--", "env", "--"]

    // A module's `exec` action (FR-MENU-01, FR-MENU-10), except that `hyprctl dispatch` runs directly,
    // because it is interpreted by its stdout (see hyprDispatch).
    function runAction(argv: var, owner: string): void {
        if (argv.length >= 2 && argv[0] === "hyprctl" && argv[1] === "dispatch")
            root.hyprDispatch(argv.slice(2), null);
        else
            root.run(root._actionPrefix.concat(argv), null, owner);
    }

    // `hyprctl dispatch <args>`. The result is read from stdout, not from the exit code
    // (hyprctl exits 0 even when the dispatch fails; 4 means no connection to Hyprland):
    // callback({ ok, kind, message, exitCode }), kind in ok | error | warning | no-connection | failed | unknown.
    function hyprDispatch(args: var, callback: var): void {
        root.run(["hyprctl", "dispatch"].concat(args), result => {
            const out = result.stdout.trim();
            const what = "hyprctl dispatch " + JSON.stringify(args);
            let kind = "unknown";
            let message = out;
            if (!result.started) {
                kind = "failed";
                message = "hyprctl could not be started";
            } else if (result.exitCode === 4) {
                kind = "no-connection";
                message = "no connection to Hyprland";
            } else if (result.exitCode !== 0) {
                kind = "failed";
                message = "exit code " + result.exitCode + (result.stderr.trim() ? ": " + result.stderr.trim() : "");
            } else if (out === "ok") {
                kind = "ok";
            } else if (out.startsWith("error:")) {
                kind = "error";
            } else if (out.startsWith("warning:")) {
                kind = "warning";
            }
            if (kind === "warning" || kind === "unknown")
                Log.warn("hyprland", what + ": " + message);
            else if (kind !== "ok")
                Log.error("hyprland", what + ": " + message);
            else
                Log.info("hyprland", what + ": ok");
            if (callback)
                callback({ ok: kind === "ok", kind: kind, message: message, exitCode: result.exitCode });
        });
    }

    // Launches a desktop entry detached from the shell (FR-LAUN-07, FR-SEC-06): the argv comes
    // from DesktopEntry.command (field codes already removed), `exec.terminal` goes in front
    // when the entry has Terminal=true, and the whole command runs in its own scope so that
    // restarting the shell does not stop it.
    function launchEntry(entry: var): void {
        if (!entry) {
            Log.error("exec", "launchEntry: no desktop entry");
            return;
        }
        const label = entry.id ? entry.id : entry.name;
        const command = Array.from(entry.command);
        if (command.length === 0) {
            Log.error("exec", "launchEntry " + label + ": the entry has no command");
            return;
        }
        const argv = entry.runInTerminal ? root.terminal.concat(command) : command;
        if (root.detected)
            root._spawn(label, argv, entry.workingDirectory);
        else
            root._pending.push({ label: label, argv: argv, workingDirectory: entry.workingDirectory });
    }

    function _spawn(label: string, argv: var, workingDirectory: string): void {
        const scope = root.uwsm ? ["uwsm", "app", "--"] : ["systemd-run", "--user", "--scope", "--"];
        const full = scope.concat(argv);
        Log.info("exec", "launch " + label + " " + JSON.stringify(full));
        const context = { command: full };
        if (workingDirectory)
            context.workingDirectory = workingDirectory;
        Quickshell.execDetached(context);
    }

    Component {
        id: listener

        Process {
            id: subscription

            property var argv: []
            property var onLine: null
            property var onEnd: null

            stdout: SplitParser {
                onRead: data => subscription.onLine(data)
            }

            // Also the case of a program that cannot be executed, which never emits `exited`.
            onRunningChanged: {
                if (subscription.running)
                    return;
                Log.info("exec", "subscription ended " + JSON.stringify(subscription.argv));
                subscription.onEnd();
                Qt.callLater(() => subscription.destroy());
            }
        }
    }

    Component {
        id: runner

        Process {
            id: process

            property var argv: []
            property var callback: null
            property string owner: ""
            property int code: -1
            property bool exited: false
            property bool outDone: false
            property bool errDone: false
            property bool finished: false

            stdout: StdioCollector {
                onStreamFinished: {
                    process.outDone = true;
                    process.check();
                }
            }
            stderr: StdioCollector {
                onStreamFinished: {
                    process.errDone = true;
                    process.check();
                }
            }

            onExited: exitCode => {
                process.code = exitCode;
                process.exited = true;
                process.check();
            }

            // A program that cannot be executed never emits `exited`: the process just stops running.
            onRunningChanged: {
                if (!process.running && !process.exited)
                    Qt.callLater(process.checkStartFailed);
            }

            function checkStartFailed(): void {
                if (!process.exited && !process.running)
                    process.finish({ started: false, exitCode: -1, stdout: "", stderr: "" });
            }

            function check(): void {
                if (process.exited && process.outDone && process.errDone)
                    process.finish({ started: true, exitCode: process.code, stdout: process.stdout.text, stderr: process.stderr.text });
            }

            function finish(result: var): void {
                if (process.finished)
                    return;
                process.finished = true;
                const program = JSON.stringify(process.argv);
                if (!result.started) {
                    const message = "could not start " + program;
                    if (process.owner)
                        Log.error(process.owner, message);
                    else
                        Log.warn("exec", message);
                } else {
                    Log.info("exec", "exit " + result.exitCode + " " + program);
                    if (result.exitCode !== 0 && process.owner)
                        Log.error(process.owner, program + " exited with code " + result.exitCode + (result.stderr.trim() ? ": " + result.stderr.trim() : ""));
                }
                if (process.callback) {
                    try {
                        process.callback(result);
                    } catch (e) {
                        Log.error("exec", "callback for " + program + " threw: " + e);
                    }
                }
                Qt.callLater(() => process.destroy());
            }
        }
    }
}
