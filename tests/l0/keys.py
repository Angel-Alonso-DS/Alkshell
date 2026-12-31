#!/usr/bin/env python3
"""FR-LAUN-05 (T): the launcher with a real keyboard and focus grab, in a nested Hyprland.

    tests/l0/keys.py             about 1 min; opens a window (the nested compositor)
    tests/l0/keys.py --control   the field does not take the focus: it must FAIL

Keys go to the nested compositor only. Needs: Hyprland session.
"""
import sys, time
sys.dont_write_bytecode = True
from pathlib import Path
from nested import Checks, Nested, Shell, output_dir, wait

CONTROL = "--control" in sys.argv[1:]
HERE = Path(__file__).resolve().parent


def unfocused(copy):
    path = copy / "launcher/LauncherPopout.qml"
    text = path.read_text()
    line = "Component.onCompleted: field.forceActiveFocus()"
    assert line in text
    path.write_text(text.replace(line, ""))


def main():
    out = output_dir("keys")
    check = Checks()
    launched = out / "launched.txt"
    report = out / "report.sh"
    report.write_text('#!/usr/bin/env bash\necho "$1" >>"' + str(launched) + '"\n')
    report.chmod(0o755)

    with Nested(out) as n:
        print(f"nested Hyprland {n.version}, out={out}" + ("  CONTROL: FAILs expected" if CONTROL else ""))
        shell = Shell(n, "keys", (HERE / "popout-harness.qml").read_text(), edit=unfocused if CONTROL else None,
                      config={"version": 1})
        for i in range(1, 13):
            shell.entry(f"l0app{i:02}", f"Name=App {i:02}\nExec={report} app{i:02}\n")
        try:
            shell.start()

            def rows():
                return (shell.ipc("harness", "popout") or {}).get("rows", {})

            def opened():
                shell.ipc("popout", "open", "launcher", "")
                return wait(lambda: (shell.status().get("popout") or {}).get("grab", {}).get("active") and rows().get("count") == 12)

            def press(*args):
                # Each wtype is a new keyboard, and connecting one makes Quickshell read the entries
                # again: wait for that before the keys, and for the one its leaving starts.
                n.key("-s", "400", *args)
                time.sleep(0.4)

            def chord(mod, key):
                press("-M", mod, "-k", key, "-m", mod)

            def moves(label, send, expected):
                send()
                check(f"{label} -> cell {expected}", rows().get("selected") == expected, rows().get("selected"))

            if not check("opens with the keyboard grab", opened()):
                return
            press("app")
            check("typing reaches the field at once", rows().get("query") == "app", rows().get("query"))
            moves("Right", lambda: press("-k", "Right"), 1)
            moves("Down", lambda: press("-k", "Down"), 6)
            moves("Left", lambda: press("-k", "Left"), 5)
            moves("Up", lambda: press("-k", "Up"), 0)
            moves("Tab", lambda: press("-k", "Tab"), 1)
            moves("Tab", lambda: press("-k", "Tab"), 2)
            moves("Shift+Tab", lambda: chord("shift", "Tab"), 1)
            moves("Shift+Tab as a keyboard sends it", lambda: press("-k", "ISO_Left_Tab"), 0)
            moves("Ctrl+J", lambda: chord("ctrl", "j"), 5)
            moves("Ctrl+K", lambda: chord("ctrl", "k"), 0)
            press(" 0")
            check("after every movement typing still reaches the field", rows().get("query") == "app 0", rows().get("query"))
            check("...and goes back to the first result", rows().get("selected") == 0 and rows().get("count") == 10, rows())
            press("-k", "Right")
            press("-k", "Return")
            wait(launched.exists, 10)
            check("Enter launches the selected entry", launched.exists() and launched.read_text() == "app02\n",
                  launched.read_text() if launched.exists() else "nothing")
            check("...and closes the launcher", wait(lambda: shell.ipc("harness", "popout") is None, 5))

            check("opens again, empty", opened() and rows().get("query") == "")
            press("ab")
            press("-k", "Escape")
            check("Esc closes it", wait(lambda: shell.ipc("harness", "popout") is None, 5))
            check("opens again", opened())
            press("app 12")
            press("-k", "KP_Enter")
            wait(lambda: launched.read_text().count("\n") == 2, 10)
            check("the keypad's Enter launches too", launched.read_text() == "app02\napp12\n", launched.read_text())
            problems = shell.lines(r"(WARN|ERROR).*(launcher|Launcher|popout)")
            check("no warnings of the launcher or the popout", not problems, problems[:3])
        finally:
            shell.stop()
            print(f"\npassed: {check.passed}, failed: {check.failed}")
    sys.exit(0 if check.failed == 0 else 1)


if __name__ == "__main__":
    main()
