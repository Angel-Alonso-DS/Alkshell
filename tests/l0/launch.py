#!/usr/bin/env python3
"""FR-LAUN-07 (T): launched applications outlive the shell's unit, in a cgroup of their own, with the user
manager's environment and the entry's folder. Real `Exec.launchEntry`, real user manager, nested compositor.

    tests/l0/launch.py             about 1 min; opens a window (the nested compositor)
    tests/l0/launch.py --control   the launch is replaced by `setsid`, which stays in the shell's cgroup: it must FAIL

It stops only the units it creates: the nested compositor, its shell and its `app-alkshell-l0n<pid>*`
applications. Needs: Hyprland session, kitty.
"""
import json, os, subprocess, sys
sys.dont_write_bytecode = True
from pathlib import Path
from nested import Checks, Nested, Shell, manager_env, output_dir, sh, wait

CONTROL = "--control" in sys.argv[1:]
PREFIX = f"l0n{os.getpid()}"
HARNESS = """
    IpcHandler {
        target: "harness"

        function launch(id: string): string {
            const entry = DesktopEntries.byId(id);
            if (!entry)
                return "no such entry";
            Applications.launch(entry);
            return "ok";
        }
    }
"""


def as_child(copy):
    path = copy / "core/Exec.qml"
    text = path.read_text()
    real = 'root.run(root._launchPrefix.concat(unit, argv), null, "launcher");'
    assert real in text
    # `setsid` with the user manager's PATH: a new session, the same cgroup as the shell.
    prefix = json.dumps(["env", "PATH=" + manager_env()["PATH"], "setsid", "-f"])
    path.write_text(text.replace(real, f"root.run({prefix}.concat(argv), null);"))


def units():
    out = sh("systemctl", "--user", "list-units", "--all", "--plain", "--no-legend", f"app-alkshell-{PREFIX}*")
    return [line.split()[0] for line in out.splitlines()]


def cgroup(pid):
    try:
        return Path(f"/proc/{pid}/cgroup").read_text().strip()
    except OSError:
        return ""


def main():
    out = output_dir("launch")
    check = Checks()
    report = out / "report.sh"
    report.write_text('#!/usr/bin/env bash\n{ echo "PWD=$PWD"; echo "PATH=$PATH"; echo "TTY=$([ -t 0 ] && echo yes || echo no)"; } >"$1.tmp"\nmv "$1.tmp" "$1"\n')
    report.chmod(0o755)
    (out / "work dir").mkdir()

    with Nested(out) as n:
        print(f"nested Hyprland {n.version}, out={out}" + ("  CONTROL: FAILs expected" if CONTROL else ""))
        # The applications get the user manager's environment, which points at the session: each entry
        # moves itself to the nested display.
        nested_env = f"env -u DISPLAY WAYLAND_DISPLAY={n.display} HYPRLAND_INSTANCE_SIGNATURE={n.sig}"
        shell = Shell(n, "launch", HARNESS, edit=as_child if CONTROL else None,
                      config={"version": 1, "exec": {"terminal": [*nested_env.split(), "kitty"]}})
        shell.entry(f"{PREFIX}win", f"Name=L0 window\nExec={nested_env} kitty --class {PREFIX}win sleep 600\n")
        for ident, extra in (("dir", f"Path={out}/work dir\n"), ("nodir", ""), ("missing", f"Path={out}/no such dir\n"),
                             ("term", "Terminal=true\n")):
            shell.entry(PREFIX + ident, f"Name=L0 {ident}\nExec={report} {out}/{ident}.txt\n{extra}")
        try:
            shell.start()

            def launch(ident):
                assert wait(lambda: shell.ipc("harness", "launch", PREFIX + ident) == "ok"), f"no entry {ident}"

            def report_of(ident):
                path = out / f"{ident}.txt"
                wait(path.exists)
                return dict(l.split("=", 1) for l in path.read_text().splitlines()) if path.exists() else {}

            def window():
                return next((c for c in n.clients() if c["class"] == f"{PREFIX}win"), None)

            launch("win")
            found = wait(window)
            if not check("the launched window is in the compositor's clients", found, f"log: {shell.log}"):
                return
            app = found["pid"]
            group = cgroup(app)
            check("it is in app-graphical.slice, in a unit named after the entry",
                  f"/app-graphical.slice/app-alkshell-{PREFIX}win@" in group, group)
            check("...not in the shell's cgroup", shell.unit not in group, group)

            shell.restart()
            check("alive after restarting the shell's unit", cgroup(app) == group != "", cgroup(app))
            check("...and still in clients", window())
            shell.stop()
            wait(lambda: shell.pid() == 0)
            check("alive after stopping the unit", cgroup(app) == group != "", cgroup(app))
            check("...and still in clients", window())
            shell.start()

            path = manager_env()["PATH"]
            for ident in ("dir", "nodir", "missing", "term"):
                launch(ident)
            got = report_of("dir")
            check("starts in the entry's folder", got.get("PWD") == f"{out}/work dir", got.get("PWD"))
            check("with the user manager's PATH, not the unit's", got.get("PATH") == path != shell.env["PATH"], got.get("PATH"))
            got = report_of("nodir")
            check("without Path= it starts in the user's folder", got.get("PWD") == os.environ["HOME"], got.get("PWD"))
            got = report_of("missing")
            check("with a folder that does not exist it starts anyway", got.get("PWD") == "/", got)
            got = report_of("term")
            check("Terminal=true runs in exec.terminal", got.get("TTY") == "yes", got)
            errors = shell.lines(r"ERROR.*\[launcher\]")
            check("no launcher error in the log", not errors, errors[:2])
        finally:
            shell.stop()
            for unit in units():
                subprocess.run(["systemctl", "--user", "stop", unit], capture_output=True, timeout=30)
            if CONTROL and (w := next((c for c in n.clients() if c["class"] == f"{PREFIX}win"), None)):
                n.hc("dispatch", f'hl.dsp.window.kill({{ window = "address:{w["address"]}" }})')
            print(f"\npassed: {check.passed}, failed: {check.failed}")
    sys.exit(0 if check.failed == 0 else 1)


if __name__ == "__main__":
    main()
