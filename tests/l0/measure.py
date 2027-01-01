#!/usr/bin/env python3
"""L0 stage A, measures and screenshots, in a nested Hyprland with the real applications of this machine.

    tests/l0/measure.py latency [reps] [fresh]   NFR-PERF-02: 30 and 5, about 4 min
    tests/l0/measure.py memory [runs]            FR-LAUN-11 (1): Pss kept after open, scroll, close; 3 runs, 5 min
    tests/l0/measure.py cycles [n]               FR-LAUN-11 (2): the FR-MENU-09 series; 20000, over an hour
    tests/l0/measure.py rss [runs]               NFR-PERF-01: tree RSS at rest against Waybar; 3 runs, 4 min
    tests/l0/measure.py shots <dir>              screenshots of the launcher

Latency is from wtype's key press to the first committed buffer of the popup (the shell) or of the layer
(rofi), both stamped by libwayland. Only the processes this script starts are signalled.

FR-MENU-09 asks for the real session: this is the nested one (tests/l0/local/memory.sh is the other).
"""
import json, os, re, signal, statistics, subprocess, sys, time
sys.dont_write_bytecode = True
from pathlib import Path
from nested import MODE, MON, RUNTIME, Nested, Shell, manager_env, nix, output_dir, sh, wait

HERE = Path(__file__).resolve().parent
HOME = str(Path.home())
ICONS = os.environ.get("L0_ICONS", "Reversal-black-dark")
WRAP = 86400 * 10 ** 6  # libwayland stamps the time of day
LINE = re.compile(r"^\[(\d\d):(\d\d):(\d\d)\.(\d{6})\]\s*(?:\{[^}]*\}\s*)?(->\s*)?(?:discarded\s+)?(\w+)[#@](\d+)\.(\w+)\((.*)\)")
HARNESS = (HERE / "popout-harness.qml").read_text()


def stamp(m):
    return ((int(m[1]) * 60 + int(m[2])) * 60 + int(m[3])) * 10 ** 6 + int(m[4])


def key_stamp(path):
    """The press of the last `key(time, code, 1)` wtype sent."""
    presses = [stamp(m) for line in Path(path).read_text(errors="replace").splitlines()
               if (m := LINE.match(line)) and m[6] == "zwp_virtual_keyboard_v1" and m[8] == "key" and m[9].strip().endswith(", 1")]
    return presses[-1]


def first_content(lines, role):
    """Stamp of the first commit with a buffer on the first new surface with `role` ('popup' or 'layer')."""
    xdg, surface, attached = {}, None, False
    for line in lines:
        m = LINE.match(line)
        if not m:
            continue
        iface, obj, what, args = m[6], m[7], m[8], m[9]
        ids = re.findall(r"(?:new id )?(\w+)[#@](\d+)", args)
        if iface == "xdg_wm_base" and what == "get_xdg_surface":
            xdg[ids[0][1]] = ids[1][1]
        elif role == "popup" and iface == "xdg_surface" and what == "get_popup" and surface is None:
            surface = xdg.get(obj)
        elif role == "layer" and what == "get_layer_surface" and surface is None:
            surface = next(i for n, i in ids if n == "wl_surface")
        elif surface is not None and iface == "wl_surface" and obj == surface:
            if what == "attach" and ids:
                attached = True
            elif what == "commit" and attached:
                return stamp(m)
    return None


def delta_ms(t0, t1):
    d = (t1 - t0) % WRAP
    return d / 1000 if d < 30e6 else None


def real_apps(**more):
    """The applications, icons and data of the session, which the test environment replaces with its own."""
    env = manager_env()
    return dict(XDG_DATA_DIRS=env["XDG_DATA_DIRS"], XDG_DATA_HOME=env.get("XDG_DATA_HOME", f"{HOME}/.local/share"),
                QS_ICON_THEME=ICONS, **more)


def new_shell(n, name, extra=None, config=None, settle=8):
    s = Shell(n, name, HARNESS, config=config or {"version": 1}, extra=real_apps(**(extra or {}))).start()
    time.sleep(settle)
    return s


def nested_env(n, **more):
    env = dict(manager_env(), WAYLAND_DISPLAY=n.display, HYPRLAND_INSTANCE_SIGNATURE=n.sig)
    for k in ("DISPLAY", "QT_QPA_PLATFORMTHEME", "QML2_IMPORT_PATH", "QT_PLUGIN_PATH"):
        env.pop(k, None)
    env.update(more)
    return env


def is_open(s):
    return (s.status().get("popout") or {}).get("id") == "launcher"


def popout(s):
    return s.ipc("harness", "popout") or {}


def smaps(pid, field):
    for line in open(f"/proc/{pid}/smaps_rollup"):
        if line.startswith(field + ":"):
            return int(line.split()[1])
    return 0


def nofile(pid):
    """Pss without the mappings backed by a file with a path (memfd and /dev/shm stay in)."""
    total, file = 0, False
    for line in open(f"/proc/{pid}/smaps"):
        head = line.split()
        if re.match(r"[0-9a-f]+-[0-9a-f]+$", head[0]):
            path = head[5] if len(head) > 5 else ""
            file = path.startswith("/") and not path.startswith(("/memfd:", "/dev/shm/"))
        elif head[0] == "Pss:" and not file:
            total += int(head[1])
    return total


def uss(pid):
    return smaps(pid, "Private_Clean") + smaps(pid, "Private_Dirty")


def descendants(root):
    parent = {}
    for d in os.listdir("/proc"):
        if d.isdigit():
            try:
                parent[int(d)] = int(open(f"/proc/{d}/stat").read().rsplit(")", 1)[1].split()[1])
            except (OSError, ValueError, IndexError):
                pass
    tree = [root]
    for p in tree:
        tree += [k for k, v in parent.items() if v == p]
    return tree


def tree_rss(pid):
    total = 0
    for p in descendants(pid):
        try:
            total += smaps(p, "Rss")
        except OSError:
            pass
    return total


def pct(values, q):
    v = sorted(values)
    return v[min(len(v) - 1, max(0, -(-len(v) * q // 100) - 1))]  # nearest rank


def problems(s):
    known = r"time zone|textinput|qt\.svg|host portal|quickshell\.dbus|focus grab is not active|Cannot open: file:"
    return [l for l in s.lines(r"\b(WARN|ERROR)\b") if not re.search(known, l)]


# ---- latency ------------------------------------------------------------------------------------------------

def press(n, key):
    """A real key press. The waits keep the keyboard wtype brings from connecting or leaving while the
    launcher opens: Quickshell reads the applications again at each."""
    log = n.out / "key.log"
    env = nested_env(n, WAYLAND_DEBUG="1")
    with open(log, "w") as f:
        subprocess.run([n.wtype, "-s", "500", "-M", "logo", "-k", key, "-m", "logo", "-s", "900"], env=env,
                       stderr=f, check=True, timeout=30)
    return log


def shell_once(n, s):
    start = s.log.stat().st_size
    keys = press(n, "F1")
    with open(s.log, errors="replace") as f:
        f.seek(start)
        commit = first_content(f.read().splitlines(), "popup")
    opened = is_open(s)
    s.ipc("launcher", "close")
    time.sleep(0.6)
    return delta_ms(key_stamp(keys), commit) if commit and opened else None


def rofi_once(n, cache):
    log, pidfile = n.out / "rofi.log", n.out / "rofi.pid"
    log.unlink(missing_ok=True)
    (n.out / f"cache-{cache}").mkdir(exist_ok=True)
    (n.out / "cache-current").unlink(missing_ok=True)
    (n.out / "cache-current").symlink_to(n.out / f"cache-{cache}")
    keys = press(n, "F2")
    commit = first_content(log.read_text(errors="replace").splitlines(), "layer") if log.exists() else None
    n.key("-k", "Escape")
    wait(lambda: not pidfile.exists() or not Path(f"/proc/{pidfile.read_text().strip() or 0}").exists(), 5)
    time.sleep(0.4)
    return delta_ms(key_stamp(keys), commit) if commit else None


def line(name, values):
    v = [x for x in values if x is not None]
    if not v:
        return f"  {name:28} no samples (0 of {len(values)})"
    return (f"  {name:28} median {statistics.median(v):6.1f}  p95 {pct(v, 95):6.1f}  min {min(v):6.1f}  "
            f"max {max(v):6.1f} ms  (n={len(v)} of {len(values)})")


def latency(n, reps=30, fresh=5):
    bus = f"DBUS_SESSION_BUS_ADDRESS=unix:path={RUNTIME}/bus"
    rofi = (f"env {bus} HOME={HOME} XDG_CONFIG_HOME={HOME}/.config XDG_CACHE_HOME={n.out}/cache-current "
            f"WAYLAND_DEBUG=1 rofi -show drun -pid {n.out}/rofi.pid >{n.out}/rofi.log 2>&1")
    n.hc("eval", 'hl.bind("SUPER + F1", hl.dsp.global("alkshell:launcher"))')
    n.hc("eval", f'hl.bind("SUPER + F2", hl.dsp.exec_cmd([[{rofi}]]))')
    print("rofi:", sh("rofi", "-version"))
    first, first_rofi, rows, rofi_rows = [], [], [], []
    debug = {"WAYLAND_DEBUG": "1"}
    for i in range(fresh):
        s = new_shell(n, f"fresh{i}", debug)
        try:
            first.append(shell_once(n, s))
        finally:
            s.stop()
        first_rofi.append(rofi_once(n, f"cold{i}"))
    s = new_shell(n, "warm", debug)
    try:
        print("applications:", (shell_once(n, s), s.ipc("launcher", "open", ""), popout(s)["rows"]["count"])[2])
        s.ipc("launcher", "close")
        rofi_once(n, "warm")
        for _ in range(reps):
            rows.append(shell_once(n, s))
            rofi_rows.append(rofi_once(n, "warm"))
    finally:
        s.stop()
    print("first opening after start")
    print(line("launcher (global shortcut)", first))
    print(line("rofi (empty cache)", first_rofi))
    print("later openings")
    print(line("launcher (global shortcut)", rows))
    print(line("rofi", rofi_rows))
    (n.out / "raw.json").write_text(json.dumps({"first": first, "first_rofi": first_rofi, "rows": rows, "rofi": rofi_rows}))
    every = first + first_rofi + rows + rofi_rows
    if any(v is None for v in every):
        print("FAIL: samples missing, no verdict")
        return False
    ok = True
    for what, good in (
            (f"median {statistics.median(rows):.1f} <= rofi {statistics.median(rofi_rows):.1f} ms",
             statistics.median(rows) <= statistics.median(rofi_rows)),
            (f"p95 {pct(rows, 95):.1f} <= 50 ms", pct(rows, 95) <= 50),
            (f"first opening, worst of {fresh}: {max(first):.1f} <= 750 ms", max(first) <= 750)):
        print(f"  {'ok  ' if good else 'FAIL'} {what}")
        ok = ok and good
    return ok


# ---- memory -------------------------------------------------------------------------------------------------

def memory(n, runs=3):
    kept = []
    for i in range(runs):
        s = new_shell(n, f"mem{i}", settle=30)
        try:
            pid = s.pid()
            before = smaps(pid, "Pss")
            assert s.ipc("launcher", "open", "").get("ok")
            time.sleep(5)
            count = popout(s)["rows"]["count"]
            for _ in range((count + 4) // 5):
                s.ipc("harness", "key", "Down")
                time.sleep(0.15)
            seen = popout(s)["rows"]
            scrolled = smaps(pid, "Pss")
            time.sleep(35)
            held = smaps(pid, "Pss")
            s.ipc("launcher", "close")
            time.sleep(35)
            after = smaps(pid, "Pss")
            kept.append(after - before)
            print(f"  run {i + 1}: {count} applications, last selected {seen['selected']}; Pss kB before {before}, "
                  f"open {scrolled}, open 35 s later {held}, closed 35 s later {after}; kept {after - before}")
            if seen["selected"] < count - 5:  # anywhere in the last row
                print("  FAIL the list was not scrolled to the end")
                return False
        finally:
            s.stop()
    worst = max(kept)
    good = worst <= 35 * 1000
    print(f"  {'ok  ' if good else 'FAIL'} Pss kept, worst of {runs}: {worst / 1000:.1f} MB <= 35 MB")
    return good


# ---- cycles -------------------------------------------------------------------------------------------------

def cycles(n, total=20000):
    s = new_shell(n, "cycles", settle=30)
    series = n.out / "memory-launcher.txt"
    rejected = 0
    try:
        pid = s.pid()
        print(f"series: {series}", flush=True)
        with open(series, "w") as f:
            for i in range(1, total + 1):
                answer = s.ipc("launcher", "open", "")
                rejected += not (isinstance(answer, dict) and answer.get("ok"))
                s.ipc("launcher", "close")
                extra = f" {nofile(pid)}" if i % 50 == 0 else ""
                f.write(f"{i} {smaps(pid, 'Pss')} {uss(pid)}{extra}\n")
                if i % 500 == 0:
                    f.flush()
                    print(f"  {i}/{total}", flush=True)
                    assert s.pid() == pid, "the shell restarted"
        drawn = len(s.lines(r"geometry id=launcher"))
        bad = problems(s)
        ignored = len(s.lines(r"\b(WARN|ERROR)\b")) - len(bad)
    finally:
        s.stop()
    verdict = subprocess.run([sys.executable, "-I", str(HERE.parent / "m0/local/memory_verdict.py"), str(series),
                              str(rejected)]).returncode == 0
    print(f"  {'ok  ' if not bad else 'FAIL'} no warnings of the shell's own {bad[:3]}")
    # FR-MENU-09 asks for a log without warnings: these are not the shell's code, but they are in it.
    print(f"  INFO warnings left out of that line (icon files, MPRIS, nested compositor): {ignored}; log: {s.log}")
    # A close can arrive before the first frame: the opening was accepted, which is what the criterion asks.
    print(f"  INFO openings that drew a frame before closing: {drawn} of {total}")
    return verdict and not bad


# ---- rss against waybar -------------------------------------------------------------------------------------

def waybar_config(n):
    """The user's Waybar config without the modules the shell does not have (as tests/n3/local/perf.sh)."""
    text = (HERE.parent / "n3/local/perf.sh").read_text()
    script = text[text.index("<<'PY'\n") + 6:text.index("\nPY\n")]
    out, removed = n.out / "waybar-config.json", n.out / "waybar-removed.txt"
    subprocess.run([sys.executable, "-I", "-c", script, f"{HOME}/.config/waybar/config", str(out), str(removed)], check=True)
    return out


def rss(n, runs=3):
    config = waybar_config(n)
    shell, waybar = [], []
    for i in range(runs):
        # Without config.json (NFR-PERF-01) and without debug messages; the launcher is never opened.
        s = Shell(n, f"rss{i}", extra=real_apps(ALKSHELL_DEBUG="0")).start()
        try:
            time.sleep(35)
            shell.append(tree_rss(s.pid()))
        finally:
            s.stop()
        with open(n.out / f"waybar-{i}.log", "w") as f:
            p = subprocess.Popen(["waybar", "-c", str(config), "-s", f"{HOME}/.config/waybar/style.css"],
                                 env=nested_env(n), stdout=f, stderr=f)
        try:
            time.sleep(35)
            assert p.poll() is None and "waybar" in n.hc("layers"), "Waybar is not on the nested output"
            waybar.append(tree_rss(p.pid))
        finally:
            for pid in reversed(descendants(p.pid)):  # only the processes this script started
                try:
                    os.kill(pid, signal.SIGTERM)
                except OSError:
                    pass
            p.wait(timeout=10)
        print(f"  run {i + 1}: shell tree RSS {shell[-1]} kB, Waybar {waybar[-1]} kB, ratio {shell[-1] / waybar[-1]:.2f}")
    ratios = [a / b for a, b in zip(shell, waybar)]
    good = max(ratios) <= 1.5
    print(f"  {'ok  ' if good else 'FAIL'} worst ratio {max(ratios):.2f} <= 1.5 (one output, {MODE})")
    return good


# ---- screenshots --------------------------------------------------------------------------------------------

def shots(n, out):
    out = Path(out).expanduser()
    out.mkdir(parents=True, exist_ok=True)
    grim = nix("--inputs-from", ".", "nixpkgs#grim") + "/bin/grim"

    def shot(name):
        time.sleep(1.2)
        path = out / f"{name}.png"
        subprocess.run([grim, "-g", "0,0 1920x520", str(path)], env=nested_env(n), check=True, timeout=20)
        print(" ", path)

    s = new_shell(n, "shots")
    try:
        s.ipc("launcher", "open", "")
        shot("1-grid")
        s.ipc("harness", "type", "co")
        shot("2-search")
        s.ipc("harness", "type", "zzzz")
        shot("3-no-results")
        s.ipc("launcher", "close")
        s.ipc("bar", "close", "")
        shot("4a-hidden-bar-closed")
        s.ipc("launcher", "open", "")
        shot("4b-hidden-bar-launcher")
        s.ipc("launcher", "close")
        s.ipc("bar", "open", "")
        time.sleep(0.8)
        s.ipc("harness", "tap", "menu")
        shot("5-under-the-button")
    finally:
        s.stop()
    return True


def main():
    what, args = sys.argv[1], sys.argv[2:]
    run = {"latency": latency, "memory": memory, "cycles": cycles, "rss": rss, "shots": shots}[what]
    args = args if what == "shots" else [int(a) for a in args]
    with Nested(output_dir(what)) as n:
        print(f"{sh('git', 'rev-parse', '--short', 'HEAD', cwd=HERE)}, nested Hyprland {n.version}, {MON} {MODE}, "
              f"icons {ICONS}, out={n.out}", flush=True)
        ok = run(n, *args)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
