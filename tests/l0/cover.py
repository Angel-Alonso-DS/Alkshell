#!/usr/bin/env python3
"""FR-BAR-06 (T): the launcher over a hidden bar and over a fullscreen window, in a nested Hyprland: the
bar's layer, the space it reserves, that windows do not move, that the popout is drawn where it should be
and that it gets the keyboard.

    tests/l0/cover.py             about 1 min; opens a window (the nested compositor)
    tests/l0/cover.py --control   the bar never goes to the overlay layer: it must FAIL

Keys go to the nested compositor only. Needs: Hyprland session, kitty.
"""
import json, subprocess, sys, time
sys.dont_write_bytecode = True
from pathlib import Path
from nested import Checks, MON, Nested, Shell, manager_env, nix, output_dir, wait

CONTROL = "--control" in sys.argv[1:]
HERE = Path(__file__).resolve().parent
# The popout with no button, centred on a 1920 px output under a 42 px bar with 4 px margins.
POPOUT = (688, 42, 544, 392)


def no_overlay(copy):
    path = copy / "bar/Bar.qml"
    text = path.read_text()
    assert "WlrLayer.Overlay" in text
    path.write_text(text.replace("WlrLayer.Overlay", "WlrLayer.Top"))


def main():
    out = output_dir("cover")
    check = Checks()
    grim = nix("--inputs-from", ".", "nixpkgs#grim") + "/bin/grim"
    with Nested(out) as n:
        print(f"nested Hyprland {n.version}, out={out}" + ("  CONTROL: FAILs expected" if CONTROL else ""))
        shell = Shell(n, "cover", (HERE / "popout-harness.qml").read_text(), edit=no_overlay if CONTROL else None,
                      config={"version": 1})
        env = dict(manager_env(), WAYLAND_DISPLAY=n.display, HYPRLAND_INSTANCE_SIGNATURE=n.sig)
        env.pop("DISPLAY", None)
        client = None

        def pixels():
            x, y, w, h = POPOUT
            return subprocess.run([grim, "-g", f"{x},{y} {w}x{h}", "-t", "ppm", "-"], env=env, capture_output=True,
                                  check=True, timeout=20).stdout

        def layer():
            """The level of the bar's layer surface (2 top, 3 overlay), or None."""
            for level, surfaces in json.loads(n.hc("-j", "layers"))[MON]["levels"].items():
                if any(s["namespace"] == "alkshell-bar" for s in surfaces):
                    return int(level)
            return None

        def reserved():
            return json.loads(n.hc("-j", "monitors"))[0]["reserved"]

        def window():
            return [(c["at"], c["size"]) for c in n.clients()]

        def is_open():
            return (shell.status().get("popout") or {}).get("id") == "launcher"

        def open_launcher():
            shell.ipc("launcher", "open", "")
            wait(lambda: (shell.status().get("popout") or {}).get("grab", {}).get("active"), 5)
            time.sleep(0.6)

        def close():
            shell.ipc("launcher", "close")
            time.sleep(0.6)

        def typed():
            n.key("-s", "400", "zq")
            time.sleep(0.4)
            return (shell.ipc("harness", "popout") or {}).get("rows", {}).get("query")

        try:
            shell.start()
            client = subprocess.Popen(["kitty", "--class", "l0cover", "sleep", "300"], env=env,
                                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            assert wait(lambda: n.clients()), "no window"
            n.hc("dispatch", 'hl.dsp.window.fullscreen({ mode = "maximized", action = "unset" })')
            time.sleep(1)

            print("a hidden bar")
            shell.ipc("bar", "close", "")
            time.sleep(0.8)
            before, closed = window(), pixels()
            check("no bar surface", layer() is None, layer())
            open_launcher()
            check("the bar is in the overlay layer", layer() == 3, layer())
            check("no space is reserved", reserved() == [0, 0, 0, 0], reserved())
            check("the window did not move", window() == before, (before, window()))
            check("the popout is drawn", pixels() != closed)
            check("centred under the bar", any("popout=688,42,544,392" in l for l in shell.lines("geometry id=launcher")),
                  shell.lines("geometry id=launcher")[-1:])
            got = typed()
            check("it gets the keyboard", got == "zq", got)
            close()
            check("closing removes the bar", layer() is None, layer())

            print("a fullscreen window")
            shell.ipc("bar", "open", "")
            n.hc("dispatch", 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set" })')
            time.sleep(1.5)
            closed = pixels()
            check("the bar is in the top layer, under the window", layer() == 2, layer())
            open_launcher()
            check("with the launcher open, in the overlay layer", layer() == 3, layer())
            check("the popout is drawn above the window", pixels() != closed)
            (shell.dir / "open.ppm").write_bytes(pixels())
            got = typed()
            check("it gets the keyboard", got == "zq", got)
            check("the window is still fullscreen", [c["fullscreen"] for c in n.clients()] == [2], n.clients())
            close()
            check("closed: the bar is back in its layer", layer() == 2 and not is_open(), layer())

            print("again, and twice in a row")
            for _ in range(2):
                open_launcher()
                check("over the window again", layer() == 3 and typed() == "zq", layer())
                close()
                check("and back", layer() == 2, layer())

            print("no window in fullscreen")
            n.hc("dispatch", 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset" })')
            time.sleep(1)
            before = window()
            open_launcher()
            check("the bar stays in the top layer", layer() == 2, layer())
            check("the window did not move", window() == before, (before, window()))
            close()

            print("a maximized window (Hyprland counts it as fullscreen)")
            n.hc("dispatch", 'hl.dsp.window.fullscreen({ mode = "maximized", action = "set" })')
            time.sleep(1.5)
            before = window()
            open_launcher()
            check("the launcher is open over it", is_open() and typed() == "zq", layer())
            check("the window did not move", window() == before, (before, window()))
            close()
            check("nor after closing", window() == before and layer() == 2, (before, window()))
            check("no crash and no new warning", not shell.lines(r"Binding loop|TypeError|ReferenceError"), shell.lines("Binding loop|TypeError"))
        finally:
            shell.stop()
            if client:
                client.terminate()
                client.wait(timeout=10)
            print(f"\npassed: {check.passed}, failed: {check.failed}")
    sys.exit(0 if check.failed == 0 else 1)


if __name__ == "__main__":
    main()
