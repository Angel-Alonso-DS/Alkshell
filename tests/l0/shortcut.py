#!/usr/bin/env python3
"""FR-LAUN-01 (T): the global shortcut `alkshell:launcher`, bound at run time as a user would try it
(`hyprctl eval 'hl.bind(…)'`), in a nested Hyprland.

    tests/l0/shortcut.py             about 1 min; opens a window (the nested compositor)
    tests/l0/shortcut.py --control   the shortcut is registered under another name: it must FAIL

Keys go to the nested compositor only. Needs: Hyprland session.
"""
import sys, time
sys.dont_write_bytecode = True
from nested import Checks, Nested, Shell, output_dir, wait

CONTROL = "--control" in sys.argv[1:]
BIND = 'hl.bind("SUPER + F9", hl.dsp.global("alkshell:launcher"))'


def renamed(copy):
    path = copy / "services/Shortcuts.qml"
    text = path.read_text()
    assert 'name: "launcher"' in text
    path.write_text(text.replace('name: "launcher"', 'name: "other"'))


def main():
    out = output_dir("shortcut")
    check = Checks()
    with Nested(out) as n:
        print(f"nested Hyprland {n.version}, out={out}" + ("  CONTROL: FAILs expected" if CONTROL else ""))
        shell = Shell(n, "shortcut", edit=renamed if CONTROL else None, config={"version": 1})
        try:
            shell.start()
            n.hc("eval", BIND)

            def opens():
                return len(shell.lines(r"\[popout\] open id=launcher"))

            def is_open():
                return (shell.status().get("popout") or {}).get("id") == "launcher"

            def press(*hold):
                n.key("-M", "logo", "-P", "F9", *hold, "-p", "F9", "-m", "logo")
                time.sleep(0.5)

            press()
            check("the key opens it", is_open())
            press()
            check("the key closes it", not is_open())
            before = opens()
            press("-s", "2000")
            check("held for 2 s: opened once and left open", is_open() and opens() == before + 1, (is_open(), opens() - before))
            press()
            check("closed again", not is_open())
            shell.restart()
            press()
            check("after restarting the shell, with no compositor reload, it opens", is_open())
        finally:
            shell.stop()
            print(f"\npassed: {check.passed}, failed: {check.failed}")
    sys.exit(0 if check.failed == 0 else 1)


if __name__ == "__main__":
    main()
