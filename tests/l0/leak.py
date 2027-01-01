#!/usr/bin/env python3
"""FR-MENU-03 (T): no key used in a popout reaches another window. A fullscreen Wayland window (wev) and a
fullscreen XWayland one (xev) sit behind each popout in a nested Hyprland, and what they receive is read.

    tests/l0/leak.py              about 3 min; opens a window (the nested compositor)
    tests/l0/leak.py power date   only those popouts

Keys go to the nested compositor only; the power popout's choice is not applied to the system. Needs:
Hyprland session.
"""
import os, re, subprocess, sys, time
sys.dont_write_bytecode = True
from pathlib import Path
from nested import Checks, Nested, Shell, manager_env, nix, output_dir, wait

HERE = Path(__file__).resolve().parent
POPOUTS = sys.argv[1:] or ["launcher", "power", "date"]
# (what is pressed, the wtype arguments). "held" is long enough for the key to repeat.
KEYS = (("Esc", ["-k", "Escape"]), ("Esc held", ["-P", "Escape", "-s", "1500", "-p", "Escape"]),
        ("Enter", ["-k", "Return"]), ("Enter held", ["-P", "Return", "-s", "1500", "-p", "Return"]))


def keeps_power(copy):
    path = copy / "services/PowerProfiles.qml"
    text, found = re.subn(r"(function set\([^)]*\)[^{]*\{)", r"\1 return;", path.read_text())
    assert found == 1
    path.write_text(text)


def received(kind, text):
    """The key events in what the window logged: none is the only right answer."""
    if kind == "wayland":
        # `sym:` follows a key event, and each key an `enter` reports as already pressed.
        return [l.strip()[:60] for l in text.splitlines() if re.search(r"^\s+sym:|wl_keyboard\] key:", l)]
    return re.findall(r"^(KeyPress|KeyRelease) event", text, re.M)


def main():
    out = output_dir("leak")
    check = Checks()
    wev = nix("--inputs-from", ".", "nixpkgs#wev") + "/bin/wev"
    xev = nix("--inputs-from", ".", "nixpkgs#xev") + "/bin/xev"
    launched = out / "launched.txt"
    report = out / "report.sh"
    report.write_text('#!/usr/bin/env bash\necho one >>"' + str(launched) + '"\n')
    report.chmod(0o755)

    with Nested(out) as n:
        print(f"nested Hyprland {n.version}, out={out}")
        shell = Shell(n, "leak", (HERE / "popout-harness.qml").read_text(), edit=keeps_power, config={"version": 1})
        shell.entry("one", f"Name=One\nExec={report}\n")
        env = dict(manager_env(), WAYLAND_DISPLAY=n.display, HYPRLAND_INSTANCE_SIGNATURE=n.sig)
        env.pop("DISPLAY", None)

        def state():
            return shell.status().get("popout")

        def opened(popout):
            shell.ipc("popout", "open", popout, "")
            return wait(lambda: (state() or {}).get("grab", {}).get("active"), 5)

        try:
            shell.start()
            n.hc("eval", f'hl.exec_cmd("printenv DISPLAY > {out}/display")')
            wait((out / "display").exists, 10)
            time.sleep(0.5)
            display = (out / "display").read_text().strip()
            assert display and display != os.environ.get("DISPLAY"), "no XWayland of its own"
            clients = (("wayland", ["stdbuf", "-oL", wev], env),
                       ("xwayland", ["stdbuf", "-oL", xev, "-event", "keyboard"], dict(env, DISPLAY=display)))
            for kind, argv, client_env in clients:
                log = out / f"{kind}.log"
                with open(log, "w") as f:
                    client = subprocess.Popen(argv, env=client_env, stdout=f, stderr=subprocess.STDOUT)
                try:
                    assert wait(lambda: n.clients(), 10), "no window"
                    time.sleep(1)
                    n.hc("dispatch", 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set" })')
                    time.sleep(1)
                    window = n.clients()[0]
                    assert window["fullscreen"] == 2 and window["xwayland"] == (kind == "xwayland"), window

                    def since(start):
                        return received(kind, log.read_text(errors="replace")[start:])

                    # The window does see keys: without this, "nothing received" would prove nothing.
                    start = log.stat().st_size
                    n.key("-s", "400", "-k", "a", "-s", "400")
                    time.sleep(0.5)
                    check(f"{kind}: the window receives a key typed into it", since(start), "nothing")

                    for popout in POPOUTS:
                        for label, keys in KEYS:
                            what = f"{kind}, {popout}, {label}"
                            if not opened(popout):
                                check(f"{what}: opens with the grab", False, state())
                                continue
                            time.sleep(0.8)
                            launched.unlink(missing_ok=True)
                            start = log.stat().st_size
                            n.key("-s", "400", *keys, "-s", "200")
                            # Well within the wait for a lost release (1.5 s): the release itself closes.
                            soon = wait(lambda: state() is None, 0.3)
                            time.sleep(1)
                            got = since(start)
                            check(f"{what}: nothing reaches the window", not got, f"{len(got)} events {got[:4]}")
                            # Enter leaves the calendar and the power popout open.
                            closes = label.startswith("Esc") or popout == "launcher"
                            check(f"{what}: {'closes at the first press' if closes else 'stays open'}",
                                  bool(soon) == closes and (state() is None) == closes, state())
                            if popout == "launcher" and label.startswith("Enter"):
                                wait(launched.exists, 5)
                                time.sleep(0.5)
                                check(f"{what}: launches once", launched.exists() and launched.read_text() == "one\n",
                                      launched.read_text() if launched.exists() else "nothing")
                            shell.ipc("popout", "close")
                            time.sleep(0.5)

                    # A press whose release never comes (the keyboard goes away with the key down).
                    for popout in POPOUTS:
                        what = f"{kind}, {popout}, Esc never released"
                        opened(popout)
                        time.sleep(0.8)
                        n.key("-s", "400", "-P", "Escape", "-s", "100")
                        check(f"{what}: closes", wait(lambda: state() is None, 12), state())
                        time.sleep(0.5)
                        start = log.stat().st_size
                        n.key("-s", "400", "-k", "b", "-s", "400")
                        time.sleep(0.5)
                        check(f"{what}: the window has the keyboard again", since(start), "nothing")
                finally:
                    client.terminate()
                    client.wait(timeout=10)
                    wait(lambda: not n.clients(), 10)
            problems = shell.lines(r"(WARN|ERROR).*(qml|launcher|popout)")
            check("no warnings of the shell", not problems, problems[:3])
        finally:
            shell.stop()
            print(f"\npassed: {check.passed}, failed: {check.failed}")
    sys.exit(0 if check.failed == 0 else 1)


if __name__ == "__main__":
    main()
