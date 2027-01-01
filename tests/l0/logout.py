#!/usr/bin/env python3
"""NFR-REC-01 (T): the compositor goes away before the session's target stops, and the unit must not be
started again without one. The shell runs with the restart policy and the start condition of
alkshell.service against a nested Hyprland that is told to exit (and, once, is killed); nothing stops the
unit from outside, as when graphical-session.target is late.

    tests/l0/logout.py [rounds]   rounds of logging out and in again (default 5); about 20 s each

Opens windows (the nested compositors). Only units of its own are signalled. Needs: Hyprland session.
"""
import os, subprocess, sys, time
sys.dont_write_bytecode = True
from nested import Checks, Nested, Shell, output_dir, sh, wait

ROUNDS = int(sys.argv[1]) if len(sys.argv) > 1 else 5


def journal(unit, since):
    return sh("journalctl", "--user", "-u", unit, "--since", f"@{since}", "--no-pager", "-o", "cat").splitlines()


def state(unit):
    return sh("systemctl", "--user", "show", unit, "-p", "ActiveState", "--value")


def main():
    out = output_dir("logout")
    check = Checks()
    print(f"out={out}")
    for i in range(1, ROUNDS + 1):
        killed = i == ROUNDS and ROUNDS > 1  # the last one dies instead of exiting
        how = "killed" if killed else "told to exit"
        with Nested(out / f"round{i}") as n:
            shell = Shell(n, "logout", config={"version": 1}, supervised=True)
            try:
                # Logging in again right after the previous round.
                shell.start()
                check(f"round {i}: the shell starts", state(shell.unit) == "active", state(shell.unit))

                if i == 1:
                    first = shell.pid()
                    subprocess.run(["systemctl", "--user", "kill", "--kill-whom=main", "-s", "SEGV", shell.unit], check=True)
                    again = wait(lambda: shell.pid() not in (0, first), 10)
                    check("a crash with the compositor alive: started again", again and shell.ready(), state(shell.unit))

                since = f"{time.time():.6f}"
                mark = shell.log.stat().st_size
                if killed:
                    subprocess.run(["systemctl", "--user", "kill", "--kill-whom=all", "-s", "KILL", n.unit], check=True)
                else:
                    n.hc("dispatch", "hl.dsp.exit()")
                check(f"round {i}: the compositor is gone", wait(lambda: state(n.unit) != "active", 15), state(n.unit))
                time.sleep(6)  # a restart, and a hyprctl that has to time out
                lines = journal(shell.unit, since)
                after = shell.log.read_text(errors="replace")[mark:]
                failures = [l for l in lines if "Main process exited" in l]
                blind = [l for l in after.splitlines() if "Failed to create wl_display" in l or "FATAL" in l]
                check(f"round {i}, compositor {how}: no start without it", not blind, f"{len(blind)}: {blind[:1]}")
                check(f"round {i}, compositor {how}: at most the one failure of losing it",
                      len(failures) <= 1 and not any("dumped" in l or "ABRT" in l for l in lines), failures)
                check(f"round {i}, compositor {how}: the unit is left stopped",
                      state(shell.unit) in ("inactive", "failed"), state(shell.unit))
                print("        " + "\n        ".join(l[:150] for l in lines if "alk-" in l or "condition" in l.lower()))
            finally:
                shell.stop()
                subprocess.run(["systemctl", "--user", "reset-failed", shell.unit], capture_output=True)
    print(f"\npassed: {check.passed}, failed: {check.failed}")
    sys.exit(0 if check.failed == 0 else 1)


if __name__ == "__main__":
    main()
