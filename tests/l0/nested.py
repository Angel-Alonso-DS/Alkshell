"""Harness of the L0 tests that need the real compositor: everything runs inside a nested Hyprland, a window
of the session. These tests are run by hand, never by `nix flake check`.

Safety (as tests/nested/teardown.sh): the nested compositor gets no seat and no session bus; the user
manager's WAYLAND_DISPLAY, DISPLAY and HYPRLAND_INSTANCE_SIGNATURE are compared before and after; the shell
under test is a transient unit of its own. Nothing of the session is stopped, restarted or signalled.

The shell runs with the environment of the unit nix/hm-module.nix declares, evaluated from this tree (tracked
files only: `git add` a new file before running).
"""
import json, os, re, shutil, subprocess, tempfile, time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
MON = "alk-test"
MODE = os.environ.get("L0_MODE", "1920x1080@144")
RUNTIME = os.environ["XDG_RUNTIME_DIR"]
HOST_DISPLAY = os.environ.get("WAYLAND_DISPLAY", "")
HOST_SIG = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")


def sh(*argv, **kw):
    return subprocess.run(argv, capture_output=True, text=True, **kw).stdout.strip()


def nix(*args):
    return sh("nix", "build", "--no-link", "--print-out-paths", *args, cwd=REPO, check=True).splitlines()[-1]


def wait(condition, seconds=15.0):
    """The first true value of `condition()`, polled; its last value at the time limit."""
    end = time.monotonic() + seconds
    while True:
        value = condition()
        if value or time.monotonic() > end:
            return value
        time.sleep(0.1)


def manager_env():
    env = {}
    for line in sh("systemctl", "--user", "show-environment", check=True).splitlines():
        k, _, v = line.partition("=")
        if v.startswith("$'") and v.endswith("'"):
            v = v[2:-1].encode().decode("unicode_escape")
        env[k] = v
    return env


def session_vars():
    return {k: v for k, v in manager_env().items() if k in ("WAYLAND_DISPLAY", "DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE")}


def unit_of_module():
    """The `Service` section of `alkshell.service` the tests need, built from this tree."""
    expr = f"""
      let
        f = builtins.getFlake "git+file://{REPO}";
        pkgs = f.inputs.nixpkgs.legacyPackages.x86_64-linux;
        hm = f.inputs.home-manager.lib.homeManagerConfiguration {{
          inherit pkgs;
          modules = [ f.homeManagerModules.default
            {{ home.username = "alk"; home.homeDirectory = "/home/alk"; home.stateVersion = "26.05"; programs.alkshell.enable = true; }} ];
        }};
        service = hm.config.systemd.user.services.alkshell.Service;
      in pkgs.writeText "unit.json" (builtins.toJSON ({{ inherit (service) Environment UnsetEnvironment ExecStart Restart; }}
        // {{ ExecCondition = service.ExecCondition or null; }}))
    """
    return json.loads(Path(nix("--impure", "--expr", expr)).read_text())


class Nested:
    """A nested Hyprland with one headless output."""

    def __init__(self, out):
        self.out = Path(out).resolve()
        self.out.mkdir(parents=True, exist_ok=True)
        self.unit = f"alk-l0-hypr-{os.getpid()}"
        self.sig = None

    def __enter__(self):
        self.before = session_vars()
        hypr = os.path.realpath(shutil.which("Hyprland"))
        self.wtype = nix("--inputs-from", ".", "nixpkgs#wtype") + "/bin/wtype"
        conf = ['hl.monitor({ output = "", mode = "1280x720", position = "auto", scale = 1 })',
                f'hl.monitor({{ output = "{MON}", mode = "{MODE}", position = "0x0", scale = 1 }})',
                'hl.config({ misc = { disable_hyprland_logo = true }, debug = { disable_logs = false } })',
                # wtype brings its own keymap: binds must be matched by symbol, not by keycode.
                'hl.config({ input = { resolve_binds_by_sym = true } })']
        lua = self.out / "hyprland.lua"
        lua.write_text("\n".join(conf) + "\n")
        (self.out / "home/.config").mkdir(parents=True, exist_ok=True)
        log = self.out / "hypr.log"
        subprocess.run(["systemd-run", "--user", "--quiet", "--collect", f"--unit={self.unit}",
                        "--property=RuntimeMaxSec=7200", "--property=TimeoutStopSec=5",
                        "--property=UnsetEnvironment=HYPRLAND_INSTANCE_SIGNATURE DISPLAY",
                        f"--property=StandardOutput=append:{log}", f"--property=StandardError=append:{log}",
                        f"--setenv=HOME={self.out}/home", f"--setenv=XDG_CONFIG_HOME={self.out}/home/.config",
                        f"--setenv=XDG_CACHE_HOME={self.out}/cache",
                        f"--setenv=WAYLAND_DISPLAY={RUNTIME}/{os.path.basename(HOST_DISPLAY)}",
                        "--setenv=HYPRLAND_NO_SD_VARS=1", "--setenv=HYPRLAND_NO_SD_NOTIFY=1",
                        f"--setenv=DBUS_SESSION_BUS_ADDRESS=unix:path={self.out}/no-bus",
                        "--setenv=LIBSEAT_BACKEND=seatd", f"--setenv=SEATD_SOCK={self.out}/no-seatd.sock",
                        "--", hypr, "-c", str(lua)], check=True)
        try:
            pid = int(sh("systemctl", "--user", "show", self.unit, "-p", "MainPID", "--value"))

            def instance():
                return [i for i in json.loads(sh("hyprctl", "instances", "-j") or "[]") if i["pid"] == pid]

            found = wait(instance, 10)
            assert found, f"the nested Hyprland did not start: {log}"
            self.sig, self.display = found[0]["instance"], found[0]["wl_socket"]
            assert self.sig != HOST_SIG and self.display != os.path.basename(HOST_DISPLAY), "that is the session's"
            time.sleep(1.5)  # an import into the user manager runs at start, on its own
            self.check_env()
            assert "Backend: sessionless" in self.hc("systeminfo"), "no confirmation that it opened no seat"
            self.version = sh("hyprctl", "-i", self.sig, "version").split()[1]
            self.hc("dismissnotify")  # "started without start-hyprland" would sit over the screenshots
            self.hc("output", "create", "headless", MON)
            time.sleep(1)
            self.hc("eval", 'hl.monitor({ output = "WAYLAND-1", disabled = true })')
            time.sleep(1.5)
            names = [m["name"] for m in json.loads(self.hc("-j", "monitors"))]
            assert names == [MON], f"outputs: {names}"
            self.hc("dismissnotify")
        except BaseException:
            self.__exit__()
            raise
        return self

    def __exit__(self, *exc):
        runtime_log = Path(RUNTIME, "hypr", self.sig or "none", "hyprland.log")
        if runtime_log.exists():
            shutil.copy(runtime_log, self.out / "hypr-runtime.log")
        subprocess.run(["systemctl", "--user", "stop", self.unit], capture_output=True, timeout=40)
        self.check_env()

    def check_env(self):
        now = session_vars()
        assert now == self.before, f"STOP: the user manager's environment changed: {self.before} -> {now}"

    def hc(self, *args):
        return sh("hyprctl", "-i", self.sig, *args, timeout=10)

    def clients(self):
        return json.loads(self.hc("-j", "clients") or "[]")

    def key(self, *args):
        """Keys into the nested compositor only (wtype arguments)."""
        env = dict(manager_env(), WAYLAND_DISPLAY=self.display)
        env.pop("DISPLAY", None)
        assert self.display != os.path.basename(HOST_DISPLAY)
        subprocess.run([self.wtype, *args], env=env, check=True, timeout=30)


class Shell:
    """The shell of this tree as a transient unit, with the environment of `alkshell.service`, on the nested
    display. `harness` is QML appended inside ShellRoot of a throwaway copy of shell/ (never packaged);
    `edit(copy)` may change that copy further."""

    def __init__(self, nested, name, harness="", config=None, extra=None, edit=None, supervised=False):
        self.n = nested
        self.dir = nested.out / name
        shutil.rmtree(self.dir, ignore_errors=True)
        for d in ("config/alkshell", "state", "data/applications"):
            (self.dir / d).mkdir(parents=True)
        if config is not None:
            (self.dir / "config/alkshell/config.json").write_text(json.dumps(config))
        copy = self.dir / "shell"
        shutil.copytree(REPO / "shell", copy, copy_function=shutil.copyfile)
        if harness:
            entry = copy / "shell.qml"
            text = entry.read_text().replace("import Quickshell\n", "import Quickshell\nimport Quickshell.Io\n", 1)
            end = text.rindex("}")
            entry.write_text(text[:end].rstrip("\n") + "\n" + harness + "}\n")
        if edit:
            edit(copy)
        self.copy = copy
        self.log = self.dir / "shell.log"
        self.unit = f"alk-l0-shell-{os.getpid()}-{name}"
        service = unit_of_module()
        self.env = dict(e.split("=", 1) for e in service["Environment"])
        self.unset = service["UnsetEnvironment"]
        # What the wrapper does and the raw quickshell needs.
        start = service["ExecStart"]
        wrapper = Path(start[0] if isinstance(start, list) else start).read_text()
        self.bin = re.search(r'^exec "([^"]+)"', wrapper, re.M).group(1)
        self.env.update(QT_QUICK_BACKEND="software", ALKSHELL_DEBUG="1", WAYLAND_DISPLAY=nested.display,
                        HYPRLAND_INSTANCE_SIGNATURE=nested.sig, XDG_CONFIG_HOME=str(self.dir / "config"),
                        XDG_STATE_HOME=str(self.dir / "state"), XDG_DATA_HOME=str(self.dir / "data"),
                        XDG_DATA_DIRS=str(self.dir / "data"))
        self.env.update(extra or {})
        # `supervised`: also the unit's restart policy and start condition. No core files: the journal still
        # says how each process ended.
        self.policy = []
        if supervised:
            self.policy = [f"--property=Restart={service['Restart']}", "--property=LimitCORE=0"]
            if service["ExecCondition"]:
                self.policy.append(f"--property=ExecCondition={service['ExecCondition']}")

    def entry(self, ident, text):
        """A desktop entry only this instance sees."""
        (self.dir / "data/applications" / f"{ident}.desktop").write_text("[Desktop Entry]\nType=Application\n" + text)

    def start(self):
        unset = " ".join(self.unset + ["DISPLAY", "__GLX_VENDOR_LIBRARY_NAME"])
        subprocess.run(["systemd-run", "--user", "--quiet", "--collect", f"--unit={self.unit}",
                        "--property=RuntimeMaxSec=7200", "--property=TimeoutStopSec=10",
                        f"--property=ExecStop=-{self.bin} kill --pid $MAINPID",
                        f"--property=UnsetEnvironment={unset}", *self.policy,
                        f"--property=StandardOutput=append:{self.log}", f"--property=StandardError=append:{self.log}",
                        *[f"--setenv={k}={v}" for k, v in self.env.items()],
                        "--", self.bin, "--no-color", "-p", str(self.copy)], check=True)
        return self.ready()

    def ready(self):
        assert wait(lambda: self.status().get("bars"), 30), f"the instance did not come up: {self.log}"
        return self

    def pid(self):
        return int(sh("systemctl", "--user", "show", self.unit, "-p", "MainPID", "--value") or 0)

    def restart(self):
        before = self.pid()
        subprocess.run(["systemctl", "--user", "restart", self.unit], check=True, timeout=40)
        assert wait(lambda: self.pid() not in (0, before), 10), "the unit did not restart"
        return self.ready()

    def stop(self):
        subprocess.run(["systemctl", "--user", "stop", self.unit], capture_output=True, timeout=40)

    def ipc(self, *args):
        r = subprocess.run([self.bin, "ipc", "--pid", str(self.pid()), "call", *args],
                           env=dict(os.environ, LC_ALL="C.UTF-8"), capture_output=True, text=True, timeout=20)
        line = r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""
        try:
            return json.loads(line)
        except ValueError:
            return line

    def status(self):
        answer = self.ipc("shell", "status")
        return answer if isinstance(answer, dict) else {}

    def lines(self, pattern):
        return [l for l in self.log.read_text(errors="replace").splitlines() if re.search(pattern, l)]


class Checks:
    def __init__(self):
        self.passed = self.failed = 0

    def __call__(self, what, condition, detail=""):
        if condition:
            self.passed += 1
            print(f"  ok   {what}")
        else:
            self.failed += 1
            print(f"  FAIL {what} {detail}")
        return bool(condition)


def output_dir(name):
    return Path(tempfile.mkdtemp(prefix=f"alkshell-l0-{name}-"))
